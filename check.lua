-- Vérification hors jeu (non chargée par la TOC) : luajit Maitrise/check.lua, depuis le dossier des add-ons.
-- Le socle Azeroth Commune est chargé avant, comme dans le jeu, par son adapter de test (AzerothCommune/tests/adaptateur/
-- socle.lua, AzerothCommune#128) : les données de chaque scénario (recettes, cours de l'HV, marchands, reventes, métiers,
-- sacs, maîtres) lui sont données en forme des réponses de ses questions (AC.remplir, qui remet d'abord le socle à neuf),
-- jamais écrites dans ses SavedVariables. Tout passe par la fonction publique Maitrise.Tranche.
local noop = function() end
C_Timer = { After = noop, NewTicker = function() return { Cancel = noop } end }
C_Item = { GetItemInfo = noop, GetItemIconByID = noop }
GetCoinTextureString = function(c) return c .. "c" end
local NIVEAU -- le niveau du personnage connecté, lu dans le jeu par la question Personnage ; nil : inconnu
UnitLevel = function() return NIVEAU end
local AC = dofile("AzerothCommune/tests/adaptateur/socle.lua")
local MOI = AC.moi()
-- Composants (dépôt voisin, chargé avant Maîtrise comme dans le jeu) : la tranche y tient un projet.
local cns = {}
for f in io.open("Composants/Composants.toc"):read("*a"):gmatch("([%w_]+)%.lua") do assert(loadfile("Composants/" .. f .. ".lua"))("Composants", cns) end
assert(Composants and Composants.Tenir, "le global Composants posé")
local ns = {}
for f in io.open("Maitrise/Maitrise.toc"):read("*a"):gmatch("([%w_]+)%.lua") do assert(loadfile("Maitrise/" .. f .. ".lua"))("Maitrise", ns) end
assert(Maitrise and Maitrise.Tranche, "le global Maitrise posé")

local M, B, TIGE = 2770, 2840, 2841 -- minerai, barre, tige
-- Un scénario : recettes { clé = { objet, nom, { composant, qté, … }, apprendre, jaune, gris, source, patron, recharge,
-- condition, objet patron } } (métier « Forge »), marchandsPatron { [clé] = marchands du patron } , temps { [clé] = secondes },
-- outils { [clé] = { { nom, objets } } }, paliers de l'HV { [id] = { { prix, qté }, … } }, marchands { [id] = prix }, revente
-- au marchand { [id] = prix }, compétence actuelle (rang) et plafond (max) du perso connecté, ses recettes connues, ses sacs
-- { [id] = nombre }, son niveau, maîtres { [métier] = { maître, … } } ; personnages et metiers : ceux des autres persos.
local dernier -- le dernier scénario : relever le redonne au socle, modifié
local function remplir(t)
  local recettes = {}
  for k, x in pairs(t.recettes) do
    local reagents = {}
    for i = 1, #x[3], 2 do reagents[#reagents + 1] = { id = x[3][i], qty = x[3][i + 1] } end
    recettes[k] = { output = x[1], made_min = 1, made_max = 1, profession = "Forge", name = x[2], reagents = reagents, level = x[4],
      yellow = x[5], grey = x[6], source = x[7] or "maître", pattern_price = x[8] ~= 0 and x[8] or nil, cooldown = x[9] or 0,
      condition = x[10], patron = x[11], marchands = t.marchandsPatron and t.marchandsPatron[k], cast = t.temps and t.temps[k],
      outils = t.outils and t.outils[k] }
  end
  local cours
  for id, paliers in pairs(t.hv or {}) do
    local tiers, qty = {}, 0
    for _, p in ipairs(paliers) do tiers[#tiers + 1] = { price = p[1], qty = p[2] }; qty = qty + p[2] end
    cours = cours or {}
    cours[id] = { min = tiers[1].price, qty = qty, tiers = tiers }
  end
  local objets
  for id, prix in pairs(t.revente or {}) do
    objets = objets or {}
    objets[id] = { nom = "#" .. id, prixRevente = prix }
  end
  local metiers = { [MOI] = { Forge = { rang = t.rang, max = t.max or 300, connues = t.connues } } }
  for g, m in pairs(t.metiers or {}) do metiers[g] = m end
  local sacs
  for id, n in pairs(t.sacs or {}) do
    sacs = sacs or {}
    sacs[id] = { sacs = n }
  end
  NIVEAU = t.niveau
  AC.remplir({ recettes = recettes, cours = cours, scan = cours and "22/11 21:00", marchands = t.marchands, objets = objets,
    metiers = metiers, personnages = t.personnages, inventaires = sacs and { [MOI] = sacs }, maitres = t.maitres })
end
local function scenario(t)
  dernier = t
  remplir(t)
  if t.refus then return Maitrise.Tranche(nil, "Forge", t.curseur) end
  return assert(Maitrise.Tranche(nil, "Forge", t.curseur))
end
-- Un nouveau relevé du socle : le dernier scénario, avec ces champs changés.
local function relever(changes)
  for k, v in pairs(changes) do dernier[k] = v end
  remplir(dernier)
end
local function achat(res, id)
  for _, a in ipairs(res.achats) do if a.id == id then return a end end
end
local function noms(res)
  local t = {}
  for _, f in ipairs(res.fabrications) do t[#t + 1] = ("%s %d-%d x%d"):format(f.nom, f.de, f.a, f.fois) end
  return table.concat(t, ", ")
end

-- La recette la moins chère par point : Lame (2 minerais) contre Bouclier (3), toujours orange de 1 à 10.
local res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = {
  [1] = { 5001, "Lame", { M, 2 }, 1, 10, 20 },
  [2] = { 5002, "Bouclier", { M, 3 }, 1, 10, 20 } } })
assert(#res.fabrications == 1 and res.fabrications[1].nom == "Lame" and res.fabrications[1].fois == 9, noms(res))
assert(res.total == 180 and res.revente == 0 and #res.trous == 0, "9 lames, 18 minerais : " .. res.total)
assert(res.sansHV and res.scan == nil, "aucun cours de l'HV : marchands seuls, signalé")

-- La revente au marchand est déduite : le Bouclier se revend 25, son coût net (30 − 25) bat la Lame (20).
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, revente = { [5002] = 25 }, recettes = {
  [1] = { 5001, "Lame", { M, 2 }, 1, 10, 20 },
  [2] = { 5002, "Bouclier", { M, 3 }, 1, 10, 20 } } })
assert(res.fabrications[1].nom == "Bouclier" and res.total == 270 and res.revente == 9 * 25, noms(res) .. " " .. res.revente)

-- Fabriquer bat acheter : la barre au marchand 100, fondue d'un minerai à 10 (Fondre, gris dès 2) : on achète le minerai.
res = scenario({ rang = 5, curseur = 10, marchands = { [M] = 10, [B] = 100 }, recettes = {
  [1] = { 5001, "Lame", { B, 1 }, 1, 10, 20 },
  [3] = { B, "Fondre", { M, 1 }, 1, 1, 2 } } })
assert(not achat(res, B) and achat(res, M).qty == 5 and res.total == 50, "barres fondues, pas achetées : " .. res.total)

-- Un intermédiaire fabriqué resert : les tiges faites pour monter de 1 à 10 servent à la Grille de 10 à 20, pas rachetées.
res = scenario({ rang = 1, curseur = 20, marchands = { [M] = 10, [TIGE] = 100 }, revente = { [TIGE] = 1 }, recettes = {
  [4] = { TIGE, "Tige", { M, 1 }, 1, 5, 10 },
  [5] = { 5005, "Grille", { TIGE, 1 }, 10, 20, 30 } } })
assert(res.fabrications[1].nom == "Tige" and res.fabrications[#res.fabrications].nom == "Grille", noms(res))
assert(not achat(res, TIGE) and res.revente > 0, "tiges réemployées, le surplus revendu")

-- Un palier plus cher est atteint quand la quantité monte : 5 minerais à 10, puis à 30.
res = scenario({ rang = 1, curseur = 11, hv = { [M] = { { 10, 5 }, { 30, 100 } } }, recettes = {
  [1] = { 5001, "Lame", { M, 1 }, 1, 20, 30 } } })
assert(achat(res, M).qty == 10 and res.total == 5 * 10 + 5 * 30, "paliers de l'HV : " .. res.total)
assert(not res.sansHV and res.scan == "22/11 21:00", "date du scan de l'HV")

-- Les recettes à recharge ou de source inconnue sont exclues ; un patron vendu compte une fois dans le total.
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = {
  [6] = { 5006, "Inconnue", { M, 1 }, 1, 10, 20, "inconnue" },
  [7] = { 5007, "Lunaire", { M, 1 }, 1, 10, 20, "patron vendu", 0, 3600 },
  [8] = { 5008, "Patron", { M, 2 }, 1, 10, 20, "patron vendu", 500 } } })
assert(#res.fabrications == 1 and res.fabrications[1].nom == "Patron", noms(res))
assert(res.patrons == 500 and res.total == 9 * 2 * 10 + 500, "patron compté une fois : " .. res.total)

-- Patron à l'HV (Maitrise#15) : une recette « inconnue » dont le patron (7001) est à l'HV est prise, au prix d'UN patron
-- (palier de 1) ; sans le patron à l'HV, ou sans objet patron, ou avec une condition, elle est écartée. Un patron vendu moins cher
-- à l'HV que chez le marchand prend le prix de l'HV, plus cher il garde celui du marchand.
local RH = { [1] = { 5001, "Lame", { M, 4 }, 1, 10, 20 }, [9] = { 5009, "Butin", { M, 1 }, 1, 10, 20, "inconnue", nil, nil, nil, 7001 } }
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RH })
assert(res.fabrications[1].nom == "Lame" and not res.fabrications[1].patronHV, "patron pas à l'HV : écartée : " .. noms(res))
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RH, hv = { [7001] = { { 100, 1 }, { 900, 1 } } } })
assert(res.fabrications[1].nom == "Butin" and res.fabrications[1].patronHV and res.fabrications[1].patron == 100
  and res.patrons == 100 and res.total == 9 * 10 + 100, "patron à l'HV compté (un seul, premier palier) : " .. res.total .. " " .. noms(res))
RH[9][11] = nil
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RH, hv = { [7001] = { { 100, 1 } } } })
assert(res.fabrications[1].nom == "Lame", "sans objet patron : écartée : " .. noms(res))
RH[9][11], RH[9][10] = 7001, "réputation : Aube d'argent"
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RH, hv = { [7001] = { { 100, 1 } } } })
assert(res.fabrications[1].nom == "Lame", "patron à l'HV mais condition : écartée : " .. noms(res))
local RV = { [1] = { 5001, "Lame", { M, 8 }, 1, 10, 20 }, [9] = { 5009, "Vendu", { M, 1 }, 1, 10, 20, "patron vendu", 500, nil, nil, 7001 } }
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RV, hv = { [7001] = { { 100, 1 } } } })
assert(res.fabrications[1].patronHV and res.patrons == 100, "patron vendu moins cher à l'HV : prix de l'HV : " .. noms(res))
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RV, hv = { [7001] = { { 800, 1 } } } })
assert(not res.fabrications[1].patronHV and res.patrons == 500, "patron vendu plus cher à l'HV : prix du marchand : " .. noms(res))
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RV })
assert(res.patrons == 500 and not res.fabrications[1].patronHV, "patron vendu, pas à l'HV : prix du marchand : " .. noms(res))
-- Un patron vendu à prix inconnu (Maitrise#21) n'est pas gratuit : écarté, sauf si son patron est à l'HV.
RV[9][8] = nil
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RV })
assert(res.fabrications[1].nom == "Lame" and res.patrons == 0, "patron vendu à prix inconnu : écarté : " .. noms(res))
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RV, hv = { [7001] = { { 100, 1 } } } })
assert(res.fabrications[1].nom == "Vendu" and res.fabrications[1].patronHV and res.patrons == 100,
  "patron vendu à prix inconnu mais à l'HV : prix de l'HV : " .. noms(res))
RV[9][8] = 500
-- Une recette déjà connue est gardée quelle que soit sa source, apprise pour 0 et sans patron à l'HV.
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RH, connues = { [9] = true }, hv = { [7001] = { { 100, 1 } } } })
assert(res.fabrications[1].nom == "Butin" and not res.fabrications[1].patronHV and res.patrons == 0 and res.total == 9 * 10,
  "recette inconnue de source mais déjà connue : prix 0, pas de patron à l'HV : " .. res.total .. " " .. noms(res))
RH[9][7] = "retirée"
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RH, connues = { [9] = true } })
assert(res.fabrications[1].nom == "Butin" and res.patrons == 0, "recette retirée mais connue : gardée : " .. noms(res))
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RH })
assert(res.fabrications[1].nom == "Lame", "recette retirée pas connue : écartée : " .. noms(res))
print("Maîtrise : patron à l'HV OK")

-- Un trou : aucune recette ne donne de point de 20 à 25.
res = scenario({ rang = 1, curseur = 25, marchands = { [M] = 10 }, recettes = {
  [1] = { 5001, "Lame", { M, 1 }, 1, 10, 20 } } })
assert(#res.trous == 1 and res.trous[1].de == 20 and res.trous[1].a == 25, "trou de 20 à 25")

-- Un composant sans prix écarte la recette et se signale.
res = scenario({ rang = 1, curseur = 5, marchands = { [M] = 10 }, recettes = {
  [1] = { 5001, "Lame", { M, 1 }, 1, 10, 20 },
  [9] = { 5009, "Mystère", { 9999, 1 }, 1, 10, 20 } } })
assert(res.fabrications[1].nom == "Lame" and res.sansPrix[1] == 9999, "composant sans prix signalé")

-- Le curseur : au-dessus de la compétence actuelle, n'importe quel niveau ; un métier pas relevé se dit.
local pas, pourquoi = Maitrise.Tranche(nil, "Forge", 1) -- compétence actuelle : 1
assert(pas == nil and pourquoi:find("dépasser", 1, true), tostring(pourquoi))
pas, pourquoi = Maitrise.Tranche(nil, "Couture", 100)
assert(pas == nil and pourquoi:find("pas relevé", 1, true), tostring(pourquoi))
print("Maîtrise : tranche (moins chère, revente, fabriquer, réemploi, paliers, exclusions, trous, sans prix) OK")

-- Temps de fabrication (AzerothCommune#70) : par étape, fabrications × temps d'incantation ; le total est leur somme.
-- Outils (AzerothCommune#71) : chacun à sa première étape, « a » d'après les sacs relevés par le socle ; sacs pas relevés : nil.
local MARTEAU = { nom = "Marteau de forgeron", objets = { 5956, 260811 } }
local BATONNET = { nom = "Bâtonnet runique en cuivre", objets = { 6218 } }
local function tigeGrille(sacs)
  return scenario({ rang = 1, curseur = 20, marchands = { [M] = 10, [TIGE] = 100 }, revente = { [TIGE] = 1 }, recettes = {
    [4] = { TIGE, "Tige", { M, 1 }, 1, 5, 10 },
    [5] = { 5005, "Grille", { TIGE, 1 }, 10, 20, 30 } }, temps = { [4] = 3, [5] = 5.5 },
    outils = { [4] = { MARTEAU }, [5] = { MARTEAU, BATONNET } }, sacs = sacs })
end
res = tigeGrille({ [260811] = 1 })
local somme = 0
for _, f in ipairs(res.fabrications) do
  assert(f.temps == f.fois * (f.nom == "Tige" and 3 or 5.5), f.nom .. " : " .. tostring(f.temps))
  somme = somme + f.temps
end
assert(res.temps == somme and somme > 0, "le total est la somme des étapes : " .. tostring(res.temps))
assert(#res.outils == 2 and res.outils[1].nom == "Marteau de forgeron" and res.outils[1].niveau == 1 and res.outils[1].a == true,
  "le couteau de l'armée gnome dans les sacs : le marteau, on l'a")
assert(res.outils[2].nom == "Bâtonnet runique en cuivre" and res.outils[2].niveau == res.fabrications[#res.fabrications].de
  and res.outils[2].a == false, "le bâtonnet manque, au niveau de la Grille")
local manque = {}
for _, e in ipairs(ns.etapesFrise(res)) do if e.outil then manque[#manque + 1] = e end end
assert(#manque == 1 and manque[1].nom == "Bâtonnet runique en cuivre" and manque[1].de == res.outils[2].niveau, "une ligne Outil, pour celui qui manque")
res = tigeGrille(nil)
assert(res.outils[1].a == false, "sacs vides : le marteau manque")
assert(ns.outils(res, nil).outils[1].a == nil, "inventaire pas relevé (un autre personnage) : on ne devine pas")
print("Maîtrise : temps de fabrication et outils OK")

-- Règle des 20 % (Maitrise#9) : Gros (7 minerais, jaune dès 20, gris à 40) et Fin (1 minerai, jaune dès 10, gris à 30).
-- À 28, Fin ne donne qu'un point sur 10 (10 minerais le point) contre 0,6 pour Gros (11,7 le point) : sans la règle, Fin
-- gagne ; avec, Gros couvre le point. Sans Gros, Fin reste (pas de trou).
local R20 = { [1] = { 5001, "Fin", { M, 1 }, 1, 10, 30 }, [2] = { 5002, "Gros", { M, 7 }, 1, 20, 40 } }
res = scenario({ rang = 28, curseur = 29, marchands = { [M] = 10 }, recettes = R20 })
assert(#res.fabrications == 1 and res.fabrications[1].nom == "Gros", "point sous 20 % évité : " .. noms(res))
res = scenario({ rang = 28, curseur = 29, marchands = { [M] = 10 }, recettes = { [1] = R20[1] } })
assert(#res.fabrications == 1 and res.fabrications[1].nom == "Fin" and #res.trous == 0, "seule recette gardée : " .. noms(res))
-- Un point à 20 % tout juste reste à la moins chère : à 26, Fin donne 0,2 (5 minerais le point) contre 0,7 pour Gros (10).
res = scenario({ rang = 26, curseur = 27, marchands = { [M] = 10 }, recettes = R20 })
assert(res.fabrications[1].nom == "Fin", "à 20 % la règle ne joue pas : " .. noms(res))
print("Maîtrise : règle des 20 % (évité si une autre recette couvre, gardé sinon) OK")

-- Conditions d'accès (AzerothCommune#67) : une recette à spécialisation n'est prise que si le personnage la connaît ; le prix
-- du maître relevé (AzerothCommune#72) compte pour une recette de maître. « Tribal » (1 minerai) contre « Lame » (2).
local RC = { [1] = { 5001, "Lame", { M, 2 }, 1, 10, 20 }, [2] = { 5002, "Tribal", { M, 1 }, 1, 10, 20, nil, nil, nil, "spécialisation : travail du cuir tribal" } }
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RC })
assert(res.fabrications[1].nom == "Lame", "recette à condition, pas connue : écartée : " .. noms(res))
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RC, connues = { [2] = true } })
assert(res.fabrications[1].nom == "Tribal", "recette à condition déjà connue : permise : " .. noms(res))
-- Le maître vend « Lame » 500 : la Lame coûte 9 × 20 + 500 = 680, le Bouclier (3 minerais, sans prix) 270 : il gagne.
local RM = { [1] = { 5001, "Lame", { M, 2 }, 1, 10, 20 }, [3] = { 5003, "Bouclier", { M, 3 }, 1, 10, 20 } }
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RM })
assert(res.fabrications[1].nom == "Lame", "sans maître relevé : la Lame : " .. noms(res))
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = RM,
  maitres = { Forge = { { pnj = 1, services = { { nom = "Lame", competence = 1, prix = 500 } } } } } })
assert(res.fabrications[1].nom == "Bouclier" and res.patrons == 0, "le prix du maître compte : " .. noms(res))
print("Maîtrise : conditions d'accès et prix du maître OK")

-- Pas d'aller-retour court (Maitrise#17) : « Clou » (de 5 à 7) coupe « Lame » (de 1 à 10). Économie minime (10 pc le point) :
-- la Lame tout du long ; grosse économie (19 pa le point) : le Clou reste.
local CLOU = 2776
local RA = { [1] = { 5001, "Lame", { M, 2 }, 1, 10, 20 }, [4] = { 5004, "Clou", { CLOU, 1 }, 5, 7, 8 } }
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 1000, [CLOU] = 1990 }, recettes = RA })
assert(#res.fabrications == 1 and res.fabrications[1].nom == "Lame", "économie minime : pas d'aller-retour : " .. noms(res))
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 1000, [CLOU] = 100 }, recettes = RA })
assert(#res.fabrications == 3 and res.fabrications[2].nom == "Clou", "grosse économie : le Clou reste : " .. noms(res))
print("Maîtrise : pas d'aller-retour court OK")

-- Le prix d'un patron se paie sur les points qu'il fait vraiment (Maitrise#33). « Lame » (20 minerais, gratuite) devient verte
-- de 26 à 29 : 25 + 33 + 50 + 100 = 208 ; « Robe » (18 minerais) les ferait pour 4 × 18 = 72 plus son patron. À 290, réparti
-- sur ses 29 points utiles (10 le point), elle passait devant pour 3 points (344 au lieu de 183) : elle ne doit pas servir.
-- À 100, elle économise sur ses points : elle sert, à la fin.
local function RR(prix) return { [1] = { 5001, "Lame", { M, 20 }, 1, 25, 30 }, [2] = { 5002, "Robe", { M, 18 }, 1, 40, 50, "patron vendu", prix } } end
res = scenario({ rang = 1, curseur = 30, marchands = { [M] = 1 }, recettes = RR(290) })
assert(#res.fabrications == 1 and res.fabrications[1].nom == "Lame" and res.patrons == 0, "patron trop cher pour ses points : " .. noms(res))
res = scenario({ rang = 1, curseur = 30, marchands = { [M] = 1 }, recettes = RR(100) })
assert(res.fabrications[#res.fabrications].nom == "Robe" and res.patrons == 100, "patron rentable sur ses points : " .. noms(res))
print("Maîtrise : prix d'un patron payé sur ses points OK")

-- Plages de couleur et fourchettes (Maitrise#11), seuils du client : orange sous le jaune, vert au milieu jaune/gris.
-- « Orange » 1-10-20 → 10 orange ; « Longue » (jaune 10, gris 50) : de 10 à 30 jaune, de 30 à 50 vert.
local function etape(r, nom) for _, f in ipairs(r.fabrications) do if f.nom == nom then return f end end end
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = { [1] = { 5001, "Orange", { M, 1 }, 1, 10, 20 } } })
local o = res.fabrications[1]
assert(o.fourchette == nil and not o.incertaine, "étape orange : pas de fourchette")
assert(#o.plages == 1 and o.plages[1].couleur == "orange" and o.plages[1].de == 1 and o.plages[1].a == 10)
local LONGUE = { [1] = { 5001, "Longue", { M, 1 }, 1, 10, 50 } }
res = scenario({ rang = 5, curseur = 50, marchands = { [M] = 10 }, recettes = LONGUE })
local l = etape(res, "Longue")
local pl = l.plages
assert(#pl == 3 and pl[1].couleur == "orange" and pl[1].a == 10 and pl[2].couleur == "jaune" and pl[2].a == 30
  and pl[3].couleur == "vert" and pl[3].de == 30 and pl[3].a == 50, "plages : orange, jaune, vert (30 = milieu)")
assert(l.fourchette and l.fourchette.bas <= l.fois and l.fois <= l.fourchette.haut, "la fourchette encadre la moyenne")
-- Surtout vert : incertaine, plus large qu'une étape jaune de même longueur (20 points).
res = scenario({ rang = 30, curseur = 50, marchands = { [M] = 10 }, recettes = LONGUE })
local vert = etape(res, "Longue")
assert(vert.incertaine and #vert.plages == 1 and vert.plages[1].couleur == "vert", "étape verte incertaine")
res = scenario({ rang = 10, curseur = 30, marchands = { [M] = 10 }, recettes = LONGUE })
local jaune = etape(res, "Longue")
assert(not jaune.incertaine and jaune.plages[1].couleur == "jaune", "étape jaune sûre")
assert(vert.fourchette.haut - vert.fourchette.bas > jaune.fourchette.haut - jaune.fourchette.bas, "le vert est plus large")
-- Contre la convolution exacte des lois géométriques (la sonde research/montee/variance.lua tire au sort, 10 000 fois) :
-- à une fabrication près, ici 20 points verts (de 50 % à 10 %).
local ps = {}
for s = 30, 49 do ps[#ps + 1] = (50 - s) / 40 end
local bas, haut = ns.fourchette(ps)
local d = { [0] = 1 }
for _, p in ipairs(ps) do
  local nd = {}
  for k, v in pairs(d) do local w = p for j = 1, 600 do nd[k + j] = (nd[k + j] or 0) + v * w; w = w * (1 - p); if w < 1e-12 then break end end end
  d = nd
end
local c, eb, eh = 0
for k = 0, 1000 do c = c + (d[k] or 0); if not eb and c >= 0.1 then eb = k end; if not eh and c >= 0.9 then eh = k end end
assert(math.abs(bas - eb) <= 1 and math.abs(haut - eh) <= 1, ("fourchette %d-%d, exacte %d-%d"):format(bas, haut, eb, eh))
print("Maîtrise : plages de couleur et fourchettes OK")

-- Le résumé (Maitrise#12) : le coût « une fois sur dix » dépasse le net moyen dès qu'une étape n'est pas orange (somme des
-- 90e centiles étape par étape, un majorant) et l'égale quand tout est orange ; le net par fabrication de chaque étape.
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = { [1] = { 5001, "Orange", { M, 1 }, 1, 10, 20 } } })
assert(res.net == res.total - res.revente and res.netUneSurDix == res.net, "tout orange : une fois sur dix = le net moyen")
res = scenario({ rang = 5, curseur = 50, marchands = { [M] = 10 }, recettes = LONGUE })
assert(res.netUneSurDix > res.net, "étape non orange : une fois sur dix au-dessus du net moyen")
assert(etape(res, "Longue").net == 10, "net par fabrication : un minerai à 10 : " .. etape(res, "Longue").net)
-- Net par fabrication = composants − revente du produit au marchand (le produit 5002 revendu 4 : 10 − 4).
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, revente = { [5002] = 4 }, recettes = { [1] = { 5002, "Lame", { M, 1 }, 1, 10, 20 } } })
assert(res.fabrications[1].net == 6, "net 10 − 4 : " .. res.fabrications[1].net)
print("Maîtrise : résumé (une fois sur dix, net par fabrication) OK")

-- Les apprentissages (Maitrise#13) : « A » (maître, 500) de 1 à 10, « B » (patron vendu, 300) à partir de 10, « C » (connue) ;
-- chaque recette à apprendre, à son niveau, avec sa source et son prix ; la connue n'a pas de ligne.
local RP = { [1] = { 5001, "A", { M, 3 }, 1, 10, 20 }, [2] = { 5002, "B", { M, 1 }, 10, 20, 30, "patron vendu", 300 } }
local MAITRE = { Forge = { { pnj = 1, services = { { nom = "A", competence = 1, prix = 500 } } } } }
res = scenario({ rang = 1, curseur = 30, marchands = { [M] = 10 }, recettes = RP, maitres = MAITRE })
local ap = res.apprentissages
assert(#ap == 2, #ap)
assert(ap[1].nom == "A" and ap[1].niveau == 1 and ap[1].source == "Maître" and ap[1].prix == 500, "A : maître, 500 : " .. tostring(ap[1].prix))
assert(ap[2].nom == "B" and ap[2].niveau == 10 and ap[2].source == "Patron" and ap[2].prix == 300, "B : patron, 300, au niveau 10 : " .. ap[2].niveau)
assert(res.patrons == 800, "le total compte les deux : " .. res.patrons)
res = scenario({ rang = 1, curseur = 30, marchands = { [M] = 10 }, recettes = RP, maitres = MAITRE, connues = { [2] = true } })
assert(#res.apprentissages == 1 and res.apprentissages[1].nom == "A", "B connue : pas de ligne")
res = scenario({ rang = 1, curseur = 30, marchands = { [M] = 10 }, recettes = RP })
assert(res.apprentissages[1].nom == "A" and res.apprentissages[1].prix == nil, "maître sans prix relevé : prix inconnu")
-- Un patron à l'HV : source « Patron à l'HV », l'objet patron pour la bulle et les clics.
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, hv = { [7001] = { { 100, 1 } } },
  recettes = { [1] = RH[1], [9] = { 5009, "Butin", { M, 1 }, 1, 10, 20, "inconnue", nil, nil, nil, 7001 } } })
assert(res.apprentissages[1].nom == "Butin" and res.apprentissages[1].source == "Patron à l'HV" and res.apprentissages[1].prix == 100
  and res.apprentissages[1].objetPatron == 7001, "patron à l'HV")
-- Un maître relevé qui enseigne gratis : prix 0 connu, pas « prix inconnu » (relecture de la PR #19).
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = { [1] = { 5001, "Lame", { M, 2 }, 1, 10, 20 } },
  maitres = { Forge = { { pnj = 1, services = { { nom = "Lame", competence = 1, prix = 0 } } } } } })
assert(res.apprentissages[1] and res.apprentissages[1].prix == 0, "prix de maître relevé à 0 : connu")
print("Maîtrise : apprentissages (niveau, source, prix, connues exclues) OK")

-- Le curseur plafonné par le rang que le personnage peut débloquer à son niveau (Maitrise#4) : Compagnon au niveau 10,
-- Expert au 20, Artisan au 35 ; la raison est rendue. Niveau pas relevé : pas de plafond deviné (300).
local LAME = { [1] = { 5001, "Lame", { M, 1 }, 1, 400, 401, "d'emblée" } } -- orange de 1 à 400, connue d'emblée
res = scenario({ rang = 140, max = 150, niveau = 25, curseur = 260, marchands = { [M] = 10 }, recettes = LAME })
assert(res.a == 225 and res.plafond == 225 and res.raisonPlafond == "225 max : Artisan au niveau 35", res.a .. " " .. tostring(res.raisonPlafond))
res = scenario({ rang = 140, max = 150, niveau = 35, curseur = 260, marchands = { [M] = 10 }, recettes = LAME })
assert(res.a == 260 and res.raisonPlafond == nil, "niveau 35 : pas de plafond sous 300")
res = scenario({ rang = 140, max = 150, curseur = 260, marchands = { [M] = 10 }, recettes = LAME })
assert(res.a == 260, "niveau pas relevé : rien de deviné")
pas, pourquoi = scenario({ rang = 75, max = 75, niveau = 8, curseur = 80, marchands = { [M] = 10 }, recettes = LAME, refus = true })
assert(pas == nil and pourquoi == "75 max : Compagnon au niveau 10", tostring(pourquoi))
assert(select(2, ns.plafondDe()) == "75 max : Compagnon au niveau 10" and ns.plafondDe() == 75)

-- Les rangs à apprendre (Maitrise#4) : de 60 (plafond 75) à 160, Compagnon (dès 60, le maître l'enseigne à 50) et Expert (à 125),
-- au prix relevé chez le maître (le moins cher ; un service du métier sans objet, à la compétence du rang) ; compté dans le total.
local MAITRES_RANG = {
  Forge = { { pnj = 1, services = { { nom = "Forge de compagnon", competence = 50, prix = 500 },
      { nom = "Gilet de compagnon", competence = 50, prix = 2, objet = 2957 } } },
    { pnj = 2, services = { { nom = "Forge de compagnon", competence = 50, prix = 450 } } } },
  Minage = { { pnj = 1, services = { { nom = "Minage de compagnon", competence = 50, prix = 1 } } } } }
res = scenario({ rang = 60, max = 75, niveau = 25, curseur = 160, marchands = { [M] = 10 }, recettes = LAME, maitres = MAITRES_RANG })
local rangs = {}
for _, a in ipairs(res.apprentissages) do if a.rang then rangs[#rangs + 1] = a end end
assert(#rangs == 2 and rangs[1].nom == "Compagnon (150)" and rangs[1].rang == 150 and rangs[1].niveau == 60 and rangs[1].source == "Maître"
  and rangs[1].prix == 450, "Compagnon à 60, 450 : " .. tostring(rangs[1] and rangs[1].prix))
assert(rangs[2].nom == "Expert (225)" and rangs[2].niveau == 125 and rangs[2].prix == nil, "Expert à 125, pas relevé : prix inconnu")
assert(res.patrons == 450 and res.total == res.totalAchats + 450 and res.net == res.total - res.revente, "le prix du rang compte : " .. res.patrons)
local fr = {}
for _, e in ipairs(ns.etapesFrise(res)) do if e.apprendre then fr[#fr + 1] = e.de .. " " .. e.nom end end
assert(table.concat(fr, ", ") == "60 Compagnon (150), 125 Expert (225)", "à leur place dans la frise : " .. table.concat(fr, ", "))
assert(ns.trancheCreer("Forge", res))
Composants.Supprimer(select(2, ns.trancheDe("Forge")).id)
assert(ns.trancheDe("Forge") == nil)
res = scenario({ rang = 60, max = 150, niveau = 25, curseur = 140, marchands = { [M] = 10 }, recettes = LAME, maitres = MAITRES_RANG })
assert(#res.apprentissages == 0 and res.patrons == 0, "rang déjà appris (plafond relevé à 150) : rien à apprendre")
-- Les patrons comptent dans le total (le prix des recettes à apprendre aussi) : B, patron vendu à 300, et le maître de A à 500.
res = scenario({ rang = 1, curseur = 30, marchands = { [M] = 10 }, recettes = RP, maitres = MAITRE })
assert(res.patrons == 800 and res.total == res.totalAchats + 800, "patrons comptés dans le total : " .. res.total)

-- Coché tout seul (Maitrise#4) : un apprentissage est fait quand le socle voit la recette connue, ou le plafond du rang.
res = scenario({ rang = 1, curseur = 30, marchands = { [M] = 10 }, recettes = RP, connues = {} })
local B = res.apprentissages[2]
assert(B.nom == "B" and not ns.appris(B, "Forge"), "B pas encore apprise")
relever({ connues = { [2] = true } }) -- le socle relève B connue (fenêtre de métier, connexion)
assert(ns.appris(B, "Forge"), "B vue connue par le socle : cochée")
relever({ max = 75 })
assert(not ns.appris({ rang = 150 }, "Forge"), "Compagnon pas encore : plafond 75")
relever({ max = 150 })
assert(ns.appris({ rang = 150 }, "Forge"), "Compagnon appris : plafond relevé à 150")

-- Où apprendre (Maitrise#4, AzerothCommune#80) : les marchands du patron, les maîtres du métier pour un rang ou une recette de
-- maître, ceux de la faction du joueur ou des deux ; rien pour un patron à l'HV.
local VAYN = { pnj = 11, nom = "Vayn", carte = 1453, x = 45, y = 60, faction = "Alliance", services = MAITRE.Forge[1].services }
local GRAK = { pnj = 12, nom = "Grak", carte = 1454, x = 10, y = 20, faction = "Horde" }
local NEUTRE = { pnj = 13, nom = "Neutre", carte = 1446, x = 5, y = 5 }
local function chez(m, prix) local c = { prix = prix } for k, v in pairs(m) do c[k] = c[k] or v end return c end
res = scenario({ rang = 1, curseur = 30, marchands = { [M] = 10 }, recettes = RP, maitres = { Forge = { VAYN, GRAK } },
  marchandsPatron = { [2] = { chez(GRAK, 300), chez(NEUTRE, 300) } } })
local ouB = ns.endroits(res.apprentissages[2], "Forge")
assert(#ouB == 1 and ouB[1].nom == "Neutre" and ouB[1].carte == 1446, "patron vendu : son marchand de la faction ou des deux")
local ouA = ns.endroits(res.apprentissages[1], "Forge")
assert(#ouA == 1 and ouA[1].nom == "Vayn" and ouA[1].x == 45, "maître : ceux du métier, de la faction")
assert(#ns.endroits({ rang = 150, source = "Maître" }, "Forge") == 1 and #ns.endroits({ patronHV = true, cle = 2 }, "Forge") == 0)
print("Maîtrise : à apprendre (rangs, prix, endroits, coché par le socle) et curseur plafonné par le niveau OK")

-- La tranche tenue (Maitrise#3) : créer, une seule par perso et métier, progression, recalculer, finir.
local function rang(r) relever({ rang = r }) end
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = { [1] = { 5001, "Lame", { M, 2 }, 1, 10, 20 } } })
local t = assert(ns.trancheCreer("Forge", res))
local _, p = ns.trancheDe("Forge")
assert(p.tenu == "Maîtrise : Forge de 1 à 10" and p.name == "Maîtrise : Forge de 1 à 10", "raison et nom : " .. tostring(p.tenu))
assert(#p.lines == 1 and p.lines[1].recette == 1 and p.lines[1].fois == 9 and not p.lines[1].id, "une ligne fabrication")
assert(ns.trancheCreer("Forge", res))
local _, p2 = ns.trancheDe("Forge")
assert(p2 == p and #Composants.Projets() == 1, "au plus une tranche par perso et métier : le projet est repris")
assert(select(2, ns.trancheDe("Forge")) == p and ns.trancheDe("Couture") == nil)
-- Un projet lancé garde ses lignes (on a acheté pour elles) : une nouvelle route fait un autre projet.
p.phase = "reunir"
assert(ns.trancheCreer("Forge", scenario({ rang = 1, curseur = 5, marchands = { [M] = 10 }, recettes = { [1] = { 5001, "Lame", { M, 2 }, 1, 10, 20 } } })))
local _, autre = ns.trancheDe("Forge")
assert(autre ~= p and autre.tenu == "Maîtrise : Forge de 1 à 5", "un autre projet")
assert(p.lines[1].fois == 9 and p.phase == "reunir" and p.name == "Maîtrise : Forge de 1 à 10" and not p.tenu, "le projet lancé intact")
Composants.Supprimer(autre.id); Composants.Supprimer(p.id)
res = scenario({ rang = 1, curseur = 10, marchands = { [M] = 10 }, recettes = { [1] = { 5001, "Lame", { M, 2 }, 1, 10, 20 } } })
t = assert(ns.trancheCreer("Forge", res))
_, p = ns.trancheDe("Forge")
-- La progression : « <métier> <compétence> / <curseur> », rien d'autre (ni avance, ni retard, ni décompte).
rang(5)
assert(ns.trancheEtat("Forge").texte == "Forge 5 / 10", ns.trancheEtat("Forge").texte)
assert(ns.trancheCompter == nil and t.faites == nil, "plus de décompte des fabrications")
-- Une tranche gardée par une version plus ancienne (faites, etapes du panneau retiré) se lit sans erreur.
t.faites, t.etapes = 3, {}
assert(ns.trancheEtat("Forge").texte == "Forge 5 / 10")
-- Recalculer : depuis 5 au même curseur, les choix de case restent.
Composants.Choix(p, M, "acheter")
local r2 = assert(ns.trancheRecalculer("Forge"))
assert(r2.de == 5 and r2.a == 10 and p.lines[1].fois == 5 and p.choix[M] == "acheter", "recalcul : lignes neuves, choix gardés")
assert(t ~= ns.trancheDe("Forge") and ns.trancheDe("Forge").faites == nil and ns.trancheDe("Forge").de == 5)
assert(p.tenu == "Maîtrise : Forge de 5 à 10", p.tenu)
-- Reprendre plus haut : même projet, nouveau curseur.
assert(ns.trancheRecalculer("Forge", 8) and p.tenu == "Maîtrise : Forge de 5 à 8" and p.name == p.tenu, "le nom suit les niveaux")
-- Finir : à la compétence du curseur, le projet est lâché, la tranche oubliée, le projet reste.
rang(8)
assert(ns.trancheEtat("Forge") == nil and p.tenu == nil and ns.trancheDe("Forge") == nil, "tranche terminée")
assert(Composants.Projet(p.id), "le projet reste dans Composants")
-- Abandonner ; un projet supprimé dans Composants fait oublier la tranche.
rang(5)
assert(ns.trancheCreer("Forge", scenario({ rang = 5, curseur = 10, marchands = { [M] = 10 }, recettes = { [1] = { 5001, "Lame", { M, 2 }, 1, 10, 20 } } })))
ns.trancheAbandonner("Forge")
assert(ns.trancheDe("Forge") == nil and Composants.Projet(p.id))
-- Une route calculée à une autre compétence (périmée) ne fait pas de tranche ; sans route non plus.
local pas, pourquoi = ns.trancheCreer("Forge", res)
assert(pas == nil and pourquoi:find("Calculer", 1, true), "route périmée refusée : " .. tostring(pourquoi))
assert(ns.trancheCreer("Forge", nil) == nil, "sans route : refusé")
res = scenario({ rang = 5, curseur = 10, marchands = { [M] = 10 }, recettes = { [1] = { 5001, "Lame", { M, 2 }, 1, 10, 20 } } })
assert(ns.trancheCreer("Forge", res))
local _, p3 = ns.trancheDe("Forge")
Composants.Supprimer(p3.id)
assert(ns.trancheDe("Forge") == nil, "projet supprimé : tranche oubliée")
-- Fin sur le signal du socle (AzerothCommune#69) : un gain de compétence relu et signalé termine la tranche, sans fenêtre.
rang(5)
assert(ns.trancheCreer("Forge", scenario({ rang = 5, curseur = 10, marchands = { [M] = 10 }, recettes = { [1] = { 5001, "Lame", { M, 2 }, 1, 10, 20 } } })))
local _, p4 = ns.trancheDe("Forge")
rang(10)
AC.signaler("Metiers") -- le socle a relu les métiers et le signale (les rappels de QuandChange)
assert(MaitriseDB.tranches[UnitGUID("player")].Forge == nil and p4.tenu == nil, "tranche terminée au signal, sans rien lire d'autre")
-- Le plafond atteint sous le curseur (75 sans Compagnon) : l'état le dit, un avertissement au chat, une seule fois.
assert(ns.trancheCreer("Forge", scenario({ rang = 70, max = 75, curseur = 80, marchands = { [M] = 10 }, recettes = { [1] = { 5001, "Lame", { M, 2 }, 1, 10, 100 } } })))
assert(ns.trancheEtat("Forge").plafond == nil, "sous le plafond : rien")
rang(75)
assert(ns.trancheEtat("Forge").plafond == 75 and ns.trancheEtat("Forge").texte:find("maître", 1, true), ns.trancheEtat("Forge").texte)
local dits, print0 = {}, print
print = function(m) dits[#dits + 1] = m end
ns.tranchesSuivre(); ns.tranchesSuivre()
print = print0
assert(#dits == 1 and dits[1]:find("plafonné à 75", 1, true), "averti une fois : " .. #dits)
ns.trancheAbandonner("Forge")
print("Maîtrise : tranche tenue (créer, une par métier, progression, recalcul garde les choix, fin, abandon, plafond) OK")

-- Un autre de mes personnages (Maitrise#5) : sa tranche part de sa compétence relevée, son curseur est plafonné par son
-- niveau, elle est tenue à son nom (au plus une par personnage et par métier, à côté de celle du connecté).
local AUTRE = "Player-6942-000000AB"
res = scenario({ rang = 5, curseur = 10, marchands = { [M] = 10 }, recettes = LAME })
assert(ns.trancheCreer("Forge", res))
relever({ personnages = { [AUTRE] = { nom = "Riwanon Kerys", niveau = 19, faction = "Horde" } },
  metiers = { [AUTRE] = { Forge = { rang = 49, max = 75 } } } })
local ra = assert(Maitrise.Tranche(AUTRE, "Forge", 200))
assert(ra.de == 49 and ra.a == 150 and ra.raisonPlafond == "150 max : Expert au niveau 20" and ra.guid == AUTRE,
  "de sa compétence, plafonnée par son niveau : " .. ra.de .. "-" .. ra.a)
assert(ns.plafondDe(AUTRE) == 150 and ns.plafondDe() == 300, "chacun son plafond")
local ta = assert(ns.trancheCreer("Forge", ra))
local _, pa = ns.trancheDe("Forge", AUTRE)
local _, pm = ns.trancheDe("Forge")
assert(pa and pm and pa ~= pm and pa.tenu == "Maîtrise : Riwanon, Forge de 49 à 150" and pm.tenu == "Maîtrise : Forge de 5 à 10",
  "deux tranches, une par personnage : " .. tostring(pa and pa.tenu))
assert(MaitriseDB.tranches[AUTRE].Forge == ta and ns.trancheEtat("Forge", AUTRE).texte == "Riwanon, Forge 49 / 150")
assert(ns.trancheCreer("Forge", ra) and select(2, ns.trancheDe("Forge", AUTRE)) == pa, "repris, pas un autre projet")
-- Sa faction pour les endroits : les maîtres de la Horde.
relever({ maitres = { Forge = { VAYN, GRAK } } })
assert(ns.endroits({ rang = 150 }, "Forge", AUTRE)[1].nom == "Grak" and ns.endroits({ rang = 150 }, "Forge")[1].nom == "Vayn")
Composants.Supprimer(pa.id); Composants.Supprimer(pm.id)
assert(ns.trancheDe("Forge", AUTRE) == nil and ns.trancheDe("Forge") == nil)
print("Maîtrise : un autre de mes personnages (sa compétence, son plafond, sa tranche, sa faction) OK")

-- Sans Composants (dépendance optionnelle) : la route se calcule, pas de tranche, et celle gardée n'est pas oubliée.
res = scenario({ rang = 5, curseur = 10, marchands = { [M] = 10 }, recettes = LAME })
local tg = assert(ns.trancheCreer("Forge", res))
local C = Composants; Composants = nil
assert(Maitrise.Tranche(nil, "Forge", 10), "la route sans Composants")
assert(ns.trancheDe("Forge") == nil and ns.trancheEtat("Forge") == nil, "pas de tranche sans Composants")
local ok, err = ns.trancheCreer("Forge", res)
assert(not ok and err:find("Composants"), "créer une tranche demande Composants")
ns.tranchesSuivre(); ns.trancheAbandonner("Forge")
assert(MaitriseDB.tranches[UnitGUID("player")].Forge == tg, "la tranche gardée attend Composants")
Composants = C
assert(ns.trancheDe("Forge") == tg, "Composants revenu : la tranche aussi")
print("Maîtrise : sans Composants (la route seule, tranche gardée) OK")
