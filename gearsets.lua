--[[
    GearCheck - set definitions
    Each set is matched by the FIRST WORD of the item's long name
    (res.items[id].enl), restricted to Head/Body/Hands/Legs/Feet armor.
    +1 / +2 versions are matched automatically (same first word).

    If a +1 piece with an abbreviated name is not recognized, add the
    abbreviation to AF1_short / AF2_short below.

    To add a custom set, append an entry to the `custom` table at the bottom:
        { name = 'Homam', prefixes = {'Homam'} },
]]

local gearsets = {}

gearsets.job_order = {
    'WAR','MNK','WHM','BLM','RDM','THF','PLD','DRK','BST','BRD',
    'RNG','SAM','NIN','DRG','SMN','BLU','COR','PUP','DNC','SCH',
}

gearsets.AF1 = {
    WAR = "Fighter's",  MNK = 'Temple',     WHM = "Healer's",   BLM = "Wizard's",
    RDM = "Warlock's",  THF = "Rogue's",    PLD = 'Gallant',    DRK = 'Chaos',
    BST = 'Beast',      BRD = 'Choral',     RNG = "Hunter's",   SAM = 'Myochin',
    NIN = 'Ninja',      DRG = 'Drachen',    SMN = "Evoker's",   BLU = 'Magus',
    COR = "Corsair's",  PUP = 'Puppetry',   DNC = "Dancer's",   SCH = "Scholar's",
}

gearsets.AF2 = {
    WAR = "Warrior's",  MNK = 'Melee',      WHM = "Cleric's",   BLM = "Sorcerer's",
    RDM = "Duelist's",  THF = "Assassin's", PLD = 'Valor',      DRK = 'Abyss',
    BST = 'Monster',    BRD = "Bard's",     RNG = "Scout's",    SAM = 'Saotome',
    NIN = 'Koga',       DRG = 'Wyrm',        SMN = "Summoner's", BLU = 'Mirage',
    COR = 'Commodore',  PUP = 'Pantin',      DNC = 'Etoile',     SCH = 'Argute',
}

gearsets.AF1_short = {}
gearsets.AF2_short = {
    SMN = {'Smn.', 'Smn', 'Summoner', 'Summoners', 'Smnr.'},
}

gearsets.Nyzul = {
    { name = 'Askar',   prefixes = {'Askar'} },
    { name = 'Denali',  prefixes = {'Denali'} },
    { name = 'Goliard', prefixes = {'Goliard'} },
}

gearsets.Salvage = {
    { name = "Ares's",      prefixes = {"Ares's", "Ares'"} },
    { name = "Skadi's",     prefixes = {"Skadi's", "Skadi'"} },
    { name = 'Usukane',      prefixes = {'Usukane'} },
    { name = "Marduk's",    prefixes = {"Marduk's", "Marduk'"} },
    { name = "Morrigan's",  prefixes = {"Morrigan's", "Morrigan'"} },
}

gearsets.custom = {
    -- { name = 'Homam',   prefixes = {'Homam'} },
    -- { name = 'Nashira', prefixes = {'Nashira'} },
}

return gearsets