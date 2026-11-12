--[[----------------------------------------------------------------------------
  Outlaw - addon d'escouade pour WoW Classic Era (1.15.x)
  Dev par Ludus
  - Fenêtre compacte : nom/classe, niveau + % XP, or, talents non dépensés, morts
  - Barre de vie, sous-zone et ressources (nourriture, eau, munitions, éclats,
    durabilité) de chaque membre, avec avertissements
  - Bouton "Partager Quêtes"
  - Suivi de progression des quêtes suivies (info-bulle au survol)
  - Alerte JcJ sauvage, duels exclus (sans journal de combat : réservé à
    Blizzard sur WoW Forever ; on examine les joueurs ennemis visibles)
  - Liste KOS "Avis de recherche" : qui nous a tués/attaqués, partagée au groupe,
    alerte quand un de ces joueurs est repéré (cible, survol, barres de nom)
  Communication : C_ChatInfo.SendAddonMessage, préfixe "OUTLAW", canal "PARTY".

  Protocole (champs séparés par "^", sous-champs par "~") :
    S^niveau^xp%^cuivre^talents^morts^CLASSE^sous-zone^zone   statut
    R^nourriture^eau^munitions^éclats^durabilité%              ressources (-1 = sans objet)
    QC                                         efface les quêtes connues de l'émetteur
    Q^titre^obj1~obj2~...                      une quête suivie
    RD                                         remise à zéro des compteurs de morts
    PVP^nom^sous-zone                          alerte JcJ
    K^nom^CLASSE^niveau^RACE^tués^attaques     entrée de la liste KOS
    KS^nom^sous-zone                           joueur KOS repéré
------------------------------------------------------------------------------]]

local PREFIX       = "OUTLAW"
local CHANNEL      = "PARTY"
local ALERT_CD     = 15     -- anti-spam d'alerte PvP par joueur (s)
local KOS_CD       = 60     -- anti-spam d'alerte KOS par ennemi (s)
local LOWHP_CD     = 10     -- anti-spam d'alerte PV bas par membre (s)
local LOW_HP       = 0.30   -- seuil d'alerte PV bas
local KOS_MAX      = 100    -- taille max de la liste KOS
local KOS_SYNC_MAX = 15     -- entrées KOS envoyées à un nouveau membre
local KILLER_WINDOW = 15    -- un ennemi qui nous a frappés < 15 s avant la mort = tueur

local MAX_ROWS = 5
local WIDTH    = 370
local ROW_H    = 44
local HEAD_H   = 28
local UNITS    = { "player", "party1", "party2", "party3", "party4" }

-- Seuils des ressources (en dessous = avertissement)
local LOW_RES = { food = 5, drink = 5, ammo = 200, shards = 2, dura = 25 }
local RES_INFO = {   -- clé, libellé court (ligne), libellé long (info-bulle), suffixe
    { "food",   "Nour.",  "Nourriture",   "" },
    { "drink",  "Eau",    "Eau",          "" },
    { "ammo",   "Munit.", "Munitions",    "" },
    { "shards", "Éclats", "Éclats d'âme", "" },
    { "dura",   "Dura",   "Durabilité",   "%" },
}

local floor = math.floor

-- Icônes (les emojis ne s'affichent pas dans les polices de WoW -> textures)
local ICON_SKULL = "|TInterface\\TargetingFrame\\UI-TargetingFrame-Skull:12:12|t"
local ICON_SWORD = "|TInterface\\Icons\\INV_Sword_04:14:14|t"

-- Sons (identifiants SOUNDKIT, valeurs de secours)
local SOUND_ALERT = (SOUNDKIT and SOUNDKIT.RAID_WARNING) or 8959
local SOUND_LOWHP = (SOUNDKIT and SOUNDKIT.TELL_MESSAGE) or 3081

local BACKDROP_TPL = BackdropTemplateMixin and "BackdropTemplate" or nil

-------------------------------------------------------------------------------
-- État
-------------------------------------------------------------------------------
local db                       -- = OutlawDB
local me = UnitName("player")  -- nom du joueur local
local data = {}                -- data[nom] = infos reçues des autres membres
local selfQuests = {}          -- quêtes suivies du joueur local
local selfRes = nil            -- ressources du joueur local
local groupGUIDs = {}          -- GUID -> nom des membres du groupe
local alertCD, kosCD, lowHPCD = {}, {}, {}
local lowHP = {}               -- nom -> true si sous le seuil de PV
local resWarned = {}           -- nom -> { clé = true } ressources déjà signalées
local lastAttacker = nil       -- dernier joueur ennemi qui nous a frappés
local testMode = false
local lastQuestSig, lastResSig = "", ""
local lastGroupSize = 0
local mainFrame, banner, rows = nil, nil, {}

-- Données factices pour /outlaw test
local TEST_MEMBERS = {
    { name = "Aldric", class = "WARRIOR", level = 12, xp = 64, money = 123456, talents = 1, deaths = 2, hasAddon = true,
      hp = 0.82, sub = "Mine de Goldshire", zone = "Forêt d'Elwynn",
      res = { food = 14, drink = -1, ammo = -1, shards = -1, dura = 18 },
      quests = { { title = "Têtes de Gnoll", objs = { "Tête de gnoll : 4/6" } },
                 { title = "Le Fermier en détresse", objs = { "Épi de maïs : 8/8", "Fermier sauvé : 0/1" } } } },
    { name = "Lyra", class = "MAGE", level = 11, xp = 12, money = 8250, talents = 0, deaths = 0, hasAddon = true,
      hp = 0.24, sub = "Mine de Goldshire", zone = "Forêt d'Elwynn",
      res = { food = 6, drink = 2, ammo = -1, shards = -1, dura = 74 },
      quests = { { title = "Têtes de Gnoll", objs = { "Tête de gnoll : 6/6" } } } },
    { name = "Brann", class = "HUNTER", level = 12, xp = 91, money = 5043210, talents = 2, deaths = 5, hasAddon = true,
      hp = 1, sub = "Comté-de-l'Or", zone = "Forêt d'Elwynn",
      res = { food = 20, drink = 8, ammo = 140, shards = -1, dura = 55 },
      quests = {} },
    { name = "Sylva", class = "WARLOCK", level = 13, xp = 3, money = 99, talents = 0, deaths = 1, hasAddon = true,
      hp = 0, dead = true, sub = "Collines de la Moisson", zone = "Marche de l'Ouest",
      res = { food = 9, drink = 11, ammo = -1, shards = 1, dura = 90 },
      quests = { { title = "Les Défias", objs = { "Bandit défias tué : 2/10" } } } },
}

-------------------------------------------------------------------------------
-- Utilitaires
-------------------------------------------------------------------------------
-- Le client WoW Forever (moteur Retail 12) peut renvoyer des "valeurs secrètes"
-- en combat ou en instance : on les traite comme inconnues (nil).
local function Open(v)
    if issecretvalue and issecretvalue(v) then return nil end
    return v
end

local function Print(msg)
    DEFAULT_CHAT_FRAME:AddMessage("|cffd4a017[Outlaw]|r " .. msg)
end

-- Retire les séparateurs du protocole d'un texte
local function Clean(s)
    return (tostring(s or ""):gsub("[%^~]", " "))
end

-- "Nom-Royaume" -> "Nom"
local function ShortName(name)
    if not name then return nil end
    return (name:match("^([^%-]+)")) or name
end

local function CurrentSubZone()
    local sub = GetSubZoneText()
    if sub and sub ~= "" then return sub end
    return GetZoneText() or ""
end

local function ClassHex(token)
    local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
    if not c then return "ffffffff" end
    return string.format("ff%02x%02x%02x", floor(c.r * 255 + 0.5), floor(c.g * 255 + 0.5), floor(c.b * 255 + 0.5))
end

local function ClassName(token)
    return (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[token]) or token or "?"
end

local function FormatMoney(copper)
    copper = floor(tonumber(copper) or 0)
    local g = floor(copper / 10000)
    local s = floor((copper % 10000) / 100)
    local c = copper % 100
    local out = ""
    if g > 0 then out = out .. g .. "|cffffd700g|r " end
    if g > 0 or s > 0 then out = out .. s .. "|cffc7c7cfs|r " end
    return out .. c .. "|cffeda55fc|r"
end

local function GetUnspentTalents()
    if UnitCharacterPoints then
        return (UnitCharacterPoints("player")) or 0
    elseif GetUnspentTalentPoints then
        return GetUnspentTalentPoints() or 0
    end
    return 0
end

local function GetXPPercent()
    local cur, max = UnitXP("player"), UnitXPMax("player")
    if max and max > 0 then return floor(cur / max * 100) end
    return 100
end

local function GetData(name)
    local d = data[name]
    if not d then
        d = { quests = {} }
        data[name] = d
    end
    return d
end

-- Bannière commune (PvP, KOS, PV bas)
local function ShowBanner(text, r, g, b, sound)
    if banner then
        banner.text:SetText(text)
        banner:SetBackdropColor(r, g, b, 0.95)
        banner.timeLeft = 8
        banner:SetAlpha(1)
        banner:Show()
    end
    pcall(PlaySound, sound or SOUND_ALERT)
end

-------------------------------------------------------------------------------
-- Ressources du joueur local (nourriture, eau, munitions, éclats, durabilité)
-------------------------------------------------------------------------------
local FOOD_SPELL, DRINK_SPELL       -- noms localisés des sorts "Nourriture"/"Boisson"
local itemKind = {}                 -- itemID -> "food" | "drink" | false

local function GetItemKind(itemID)
    local k = itemKind[itemID]
    if k ~= nil then return k end
    FOOD_SPELL  = FOOD_SPELL  or GetSpellInfo(433)   -- sort "Nourriture"
    DRINK_SPELL = DRINK_SPELL or GetSpellInfo(430)   -- sort "Boisson"
    local spell = GetItemSpell(itemID)
    if spell then
        if spell == FOOD_SPELL then k = "food"
        elseif spell == DRINK_SPELL then k = "drink"
        else k = false end
        itemKind[itemID] = k
        return k
    end
    -- infos de l'objet pas encore en cache : on ne mémorise le "non" que si l'objet est connu
    if GetItemInfo(itemID) then itemKind[itemID] = false end
    return false
end

local GetNumSlots = (C_Container and C_Container.GetContainerNumSlots) or GetContainerNumSlots

local function GetSlotItem(bag, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        local info = C_Container.GetContainerItemInfo(bag, slot)
        if info then return info.itemID, info.stackCount end
        return nil
    end
    local _, count = GetContainerItemInfo(bag, slot)
    local id = GetContainerItemID and GetContainerItemID(bag, slot)
    return id, count
end

local function CollectMyResources()
    local food, drink = 0, 0
    for bag = 0, NUM_BAG_SLOTS or 4 do
        for slot = 1, (GetNumSlots(bag) or 0) do
            local id, count = GetSlotItem(bag, slot)
            if id then
                local k = GetItemKind(id)
                if k == "food" then food = food + (count or 1)
                elseif k == "drink" then drink = drink + (count or 1) end
            end
        end
    end

    local _, class = UnitClass("player")
    -- l'eau ne compte que pour les classes à mana
    if UnitPowerType("player") ~= 0 then drink = -1 end

    -- munitions : chasseurs uniquement (emplacement 0 = munitions)
    local ammo = -1
    if class == "HUNTER" then ammo = GetInventoryItemCount("player", 0) or 0 end

    -- éclats d'âme (objet 6265) : démonistes uniquement
    local shards = -1
    if class == "WARLOCK" then shards = GetItemCount(6265) or 0 end

    -- durabilité : pièce d'équipement la plus abîmée
    local dura
    for slot = 1, 18 do
        local cur, max = GetInventoryItemDurability(slot)
        if cur and max and max > 0 then
            local p = floor(cur / max * 100)
            if not dura or p < dura then dura = p end
        end
    end

    return { food = food, drink = drink, ammo = ammo, shards = shards, dura = dura or -1 }
end

-- Liste des ressources basses : { {clé, texte}, ... }
local function GetResourceWarnings(res)
    local out = {}
    if not res then return out end
    for _, info in ipairs(RES_INFO) do
        local key, short, _, suffix = info[1], info[2], info[3], info[4]
        local v = res[key]
        if v and v >= 0 and v < LOW_RES[key] then
            out[#out + 1] = { key, short .. " " .. v .. suffix }
        end
    end
    return out
end

-- Signale une seule fois dans le chat chaque ressource qui passe sous le seuil
local readyAt = 0   -- pas d'annonce juste après la connexion (cache d'objets incomplet)
local function AnnounceResources(name, warnings)
    if testMode or GetTime() < readyAt then return end
    local prev = resWarned[name] or {}
    local now, fresh = {}, {}
    for _, w in ipairs(warnings) do
        now[w[1]] = true
        if not prev[w[1]] then fresh[#fresh + 1] = w[2] end
    end
    resWarned[name] = now
    if #fresh > 0 then
        local who = (name == me) and "Vous" or name
        Print("|cffff8000Ressources basses|r - " .. who .. " : " .. table.concat(fresh, ", "))
    end
end

-------------------------------------------------------------------------------
-- Envoi de messages
-------------------------------------------------------------------------------
local function Send(msg)
    if testMode or not IsInGroup() then return end
    if C_ChatInfo and C_ChatInfo.SendAddonMessage then
        C_ChatInfo.SendAddonMessage(PREFIX, msg, CHANNEL)
    elseif SendAddonMessage then
        SendAddonMessage(PREFIX, msg, CHANNEL)
    end
end

local function BroadcastStatus()
    local _, token = UnitClass("player")
    Send(table.concat({
        "S", UnitLevel("player"), GetXPPercent(), GetMoney(), GetUnspentTalents(),
        db and db.deaths[me] or 0, token or "", Clean(CurrentSubZone()), Clean(GetZoneText()),
    }, "^"))
end

local function BroadcastResources(force)
    selfRes = CollectMyResources()
    local r = selfRes
    local msg = table.concat({ "R", r.food, r.drink, r.ammo, r.shards, r.dura }, "^")
    if not force and msg == lastResSig then return end
    lastResSig = msg
    Send(msg)
end

-- Quêtes suivies du joueur local : { {title=, objs={...}}, ... }
local function CollectMyQuests()
    local out = {}
    if not (GetNumQuestWatches and GetQuestIndexForWatch) then return out end
    for w = 1, GetNumQuestWatches() do
        local idx = GetQuestIndexForWatch(w)
        if idx then
            local title, _, _, isHeader = GetQuestLogTitle(idx)
            if title and not isHeader then
                local objs = {}
                for o = 1, GetNumQuestLeaderBoards(idx) do
                    local text = GetQuestLogLeaderBoard(o, idx)
                    if text then objs[#objs + 1] = text end
                end
                out[#out + 1] = { title = title, objs = objs }
            end
        end
    end
    return out
end

local function BroadcastQuests(force)
    selfQuests = CollectMyQuests()
    local lines = {}
    for _, q in ipairs(selfQuests) do
        local objs = {}
        for _, o in ipairs(q.objs) do objs[#objs + 1] = Clean(o) end
        lines[#lines + 1] = strsub("Q^" .. Clean(q.title) .. "^" .. table.concat(objs, "~"), 1, 250)
    end
    local sig = table.concat(lines, "\n")
    if not force and sig == lastQuestSig then return end
    lastQuestSig = sig
    Send("QC")
    for _, line in ipairs(lines) do Send(line) end
end

-- Envois temporisés : regroupe les rafales d'événements
local pendingStatus, pendingQuests, pendingRes = false, false, false
local function ScheduleStatus()
    if pendingStatus then return end
    pendingStatus = true
    C_Timer.After(1.5, function() pendingStatus = false; BroadcastStatus() end)
end
local function ScheduleQuests(force)
    if pendingQuests and not force then return end
    pendingQuests = true
    C_Timer.After(1.5, function() pendingQuests = false; BroadcastQuests(force) end)
end
local function ScheduleResources(force)
    if pendingRes and not force then return end
    pendingRes = true
    C_Timer.After(2, function() pendingRes = false; BroadcastResources(force) end)
end

-------------------------------------------------------------------------------
-- Liste KOS "Avis de recherche"
-------------------------------------------------------------------------------
local function PruneKOS()
    local count, oldestName, oldest = 0, nil, nil
    for name, e in pairs(db.kos) do
        count = count + 1
        if not oldest or (e.last or 0) < oldest then oldest, oldestName = e.last or 0, name end
    end
    if count > KOS_MAX and oldestName then db.kos[oldestName] = nil end
end

local function KOSEntry(name)
    local e = db.kos[name]
    if not e then
        e = { kills = 0, attacks = 0, last = time() }
        db.kos[name] = e
        PruneKOS()
    end
    return e
end

local function FillFromGUID(e, guid)
    if guid and GetPlayerInfoByGUID then
        local _, class, _, race = GetPlayerInfoByGUID(guid)
        e.class = class or e.class
        e.race = race or e.race
    end
end

local function SendKOS(name)
    local e = db.kos[name]
    if not e then return end
    Send(table.concat({ "K", Clean(name), e.class or "", e.level or 0, e.race or "", e.kills or 0, e.attacks or 0 }, "^"))
end

-- Enregistre un ennemi qui a attaqué (ou tué, si killed) un membre du groupe
local function RecordEnemy(guid, rawName, killed)
    local name = ShortName(rawName)
    if not name then return end
    local isNew = db.kos[name] == nil
    local e = KOSEntry(name)
    FillFromGUID(e, guid)
    local now = time()
    local changed = isNew
    if killed then
        e.kills = (e.kills or 0) + 1
        changed = true
    elseif not e.lastAttack or now - e.lastAttack > 60 then
        e.attacks = (e.attacks or 0) + 1   -- une "attaque" par rencontre (60 s)
        e.lastAttack = now
        changed = true
    end
    e.last, e.zone = now, CurrentSubZone()
    kosCD[name] = GetTime()   -- pas d'alerte "repéré" pour un ennemi qu'on combat déjà
    if isNew then Print("|cffb048f8" .. name .. "|r ajouté à l'avis de recherche.") end
    if changed then SendKOS(name) end
end

-- Alerte quand un joueur KOS est repéré (cible, survol, barre de nom, journal de combat)
local function CheckKOS(name, unit, reporter, reportZone)
    local e = name and db.kos[name]
    if not e then return end
    if unit and groupGUIDs[Open(UnitGUID(unit)) or ""] then return end   -- jamais un membre du groupe
    local now = GetTime()
    if kosCD[name] and now - kosCD[name] < KOS_CD then return end
    kosCD[name] = now

    if unit then
        local lvl = Open(UnitLevel(unit))
        if lvl and lvl > 0 then e.level = lvl end
        FillFromGUID(e, Open(UnitGUID(unit)))
    end
    local zone = reportZone or CurrentSubZone()
    e.seen, e.seenZone = time(), zone

    local desc = "|c" .. ClassHex(e.class) .. name .. "|r"
    if e.level and e.level > 0 then desc = desc .. " (" .. e.level .. ")" end
    local by = reporter and (" par " .. reporter) or ""
    ShowBanner(ICON_SKULL .. " AVIS DE RECHERCHE : " .. name .. " repéré" .. by .. " à " .. zone .. " !",
        0.35, 0.05, 0.45, SOUND_ALERT)
    Print("|cffb048f8AVIS DE RECHERCHE|r : " .. desc .. " repéré" .. by .. " à " .. zone ..
        " (a tué " .. (e.kills or 0) .. " fois, attaqué " .. (e.attacks or 0) .. " fois)")
    if not reporter then Send("KS^" .. Clean(name) .. "^" .. Clean(zone)) end
end

local function CheckUnitKOS(unit)
    if unit and UnitExists(unit) and Open(UnitIsPlayer(unit)) then
        CheckKOS(ShortName(Open(UnitName(unit))), unit)
    end
end

-- Envoie les entrées KOS les plus récentes (pour un nouveau membre)
local function SyncKOS()
    local list = {}
    for name, e in pairs(db.kos) do list[#list + 1] = { name = name, last = e.last or 0 } end
    table.sort(list, function(a, b) return a.last > b.last end)
    for i = 1, math.min(#list, KOS_SYNC_MAX) do
        local name = list[i].name
        C_Timer.After(i * 0.4, function() SendKOS(name) end)
    end
end

-------------------------------------------------------------------------------
-- Membres du groupe (dynamique : player, party1..party4)
-------------------------------------------------------------------------------
local function GetMembers()
    if testMode then return TEST_MEMBERS end
    local list = {}
    for _, unit in ipairs(UNITS) do
        if UnitExists(unit) then
            local name = UnitName(unit)
            if name then
                local _, token = UnitClass(unit)
                local m
                if unit == "player" then
                    m = { name = name, class = token, level = UnitLevel("player"), xp = GetXPPercent(),
                          money = GetMoney(), talents = GetUnspentTalents(), deaths = db.deaths[name] or 0,
                          quests = selfQuests, res = selfRes, sub = CurrentSubZone(), zone = GetZoneText(),
                          hasAddon = true }
                else
                    local d = data[name]
                    m = { name = name, class = token, level = UnitLevel(unit), hasAddon = d ~= nil }
                    if d then
                        m.class = token or d.class
                        m.xp, m.money, m.talents = d.xp, d.money, d.talents
                        m.deaths, m.quests, m.res = d.deaths, d.quests, d.res
                        m.sub, m.zone = d.sub, d.zone
                    end
                end
                -- PV en direct (API native, fonctionne aussi sans l'addon)
                local hpCur, hpMax = Open(UnitHealth(unit)), Open(UnitHealthMax(unit))
                m.hpCur, m.hpMax = hpCur, hpMax
                m.hp = (hpCur and hpMax and hpMax > 0) and (hpCur / hpMax) or nil
                m.dead = Open(UnitIsDeadOrGhost(unit)) and true or false
                m.offline = Open(UnitIsConnected(unit)) == false
                list[#list + 1] = m
            end
        end
    end
    return list
end

local function RebuildGroupCache()
    wipe(groupGUIDs)
    local present = {}
    for _, unit in ipairs(UNITS) do
        if UnitExists(unit) then
            local guid, name = Open(UnitGUID(unit)), Open(UnitName(unit))
            if guid then groupGUIDs[guid] = name end
            if name then present[name] = true end
        end
    end
    -- oublie les données des joueurs qui ont quitté le groupe
    for name in pairs(data) do
        if not present[name] then data[name], lowHP[name], resWarned[name] = nil, nil, nil end
    end
end

-- Alerte quand un membre passe sous le seuil de PV
local function CheckHealth(unit)
    if testMode or not unit or not unit:match("^party%d$") or not UnitExists(unit) then return end
    local name = Open(UnitName(unit))
    local cur, max = Open(UnitHealth(unit)), Open(UnitHealthMax(unit))
    if not name or not cur or not max or max <= 0 or Open(UnitIsDeadOrGhost(unit)) then
        if name then lowHP[name] = nil end
        return
    end
    local pct = cur / max
    if pct < LOW_HP and not lowHP[name] then
        lowHP[name] = true
        local now = GetTime()
        if not lowHPCD[name] or now - lowHPCD[name] >= LOWHP_CD then
            lowHPCD[name] = now
            ShowBanner(name .. " à " .. floor(pct * 100) .. "% PV !", 0.55, 0.28, 0.0, SOUND_LOWHP)
        end
    elseif pct >= LOW_HP + 0.10 then
        lowHP[name] = nil   -- hystérésis pour éviter les alertes en boucle
    end
end

-------------------------------------------------------------------------------
-- Interface
-------------------------------------------------------------------------------
local function UpdateUI()
    if not mainFrame then return end
    local members = GetMembers()
    local n = math.min(#members, MAX_ROWS)

    for i = 1, MAX_ROWS do
        local row, m = rows[i], members[i]
        if m and i <= n then
            row.member = m
            local hex = ClassHex(m.class)
            row.name:SetText("|c" .. hex .. m.name .. "|r |c" .. hex .. "(" .. ClassName(m.class) .. ")|r")

            local lvl = m.level and m.level > 0 and m.level or "?"
            row.level:SetText("Lvl " .. lvl .. " - " .. (m.xp and (m.xp .. "%") or "?"))

            row.gold:SetText(m.money and FormatMoney(m.money) or "|cff808080Or : ?|r")

            if m.talents and m.talents > 0 then
                row.talent:SetText("|cff00ff00[+" .. m.talents .. (m.talents > 1 and " Talents]" or " Talent]") .. "|r")
            else
                row.talent:SetText("")
            end

            row.deaths:SetText(ICON_SKULL .. " " .. (m.deaths or "-"))

            -- Ressources basses
            local warnings = GetResourceWarnings(m.res)
            local parts = {}
            for _, w in ipairs(warnings) do parts[#parts + 1] = w[2] end
            row.warn:SetText(#parts > 0 and ("|cffff8000" .. table.concat(parts, " / ") .. "|r") or "")
            if m.res then AnnounceResources(m.name, warnings) end

            -- Barre de vie
            local bar = row.hp
            if m.offline then
                bar:SetValue(0); bar.text:SetText("|cff808080Hors ligne|r")
            elseif m.dead then
                bar:SetValue(0); bar.text:SetText("|cffff2020MORT|r")
            elseif m.hp then
                bar:SetValue(m.hp)
                bar.text:SetText(floor(m.hp * 100) .. "%")
                if m.hp > 0.5 then bar:SetStatusBarColor(0.1, 0.8, 0.1)
                elseif m.hp > LOW_HP then bar:SetStatusBarColor(0.9, 0.8, 0.1)
                else bar:SetStatusBarColor(0.9, 0.1, 0.1) end
            else
                bar:SetValue(0); bar.text:SetText("?")
            end
            local danger = m.hp and m.hp < LOW_HP and not m.dead and not m.offline
            if danger then
                row.bg:SetColorTexture(1, 0, 0, 0.18)   -- membre en danger : fond rouge
            else
                row.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0.02)
            end

            -- Sous-zone
            row.zone:SetText(m.sub and m.sub ~= "" and ("|cffa0c8ff" .. m.sub .. "|r") or "|cff808080Zone : ?|r")

            row:SetShown(not db.collapsed)
        else
            row.member = nil
            row:Hide()
        end
    end

    if db.collapsed then
        mainFrame:SetHeight(HEAD_H)
        mainFrame.collapse:SetText("+")
    else
        mainFrame:SetHeight(HEAD_H + n * ROW_H + 4)
        mainFrame.collapse:SetText("-")
    end
end

local function ShowTooltip(row)
    local m = row.member
    if not m then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    GameTooltip:AddLine("|c" .. ClassHex(m.class) .. m.name .. "|r")

    if m.sub then
        local where = m.sub
        if m.zone and m.zone ~= "" and m.zone ~= m.sub then where = where .. " (" .. m.zone .. ")" end
        GameTooltip:AddLine("Zone : " .. where, 0.63, 0.78, 1)
    end
    if m.hpCur and m.hpMax and m.hpMax > 0 then
        GameTooltip:AddLine("PV : " .. m.hpCur .. " / " .. m.hpMax, 0.8, 0.8, 0.8)
    end

    if not m.hasAddon then
        GameTooltip:AddLine("Outlaw non détecté chez ce joueur.", 0.6, 0.6, 0.6)
        GameTooltip:Show()
        return
    end

    if m.res then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Ressources", 1, 0.82, 0)
        for _, info in ipairs(RES_INFO) do
            local key, long, suffix = info[1], info[3], info[4]
            local v = m.res[key]
            if v and v >= 0 then
                if v < LOW_RES[key] then
                    GameTooltip:AddLine("  " .. long .. " : " .. v .. suffix, 1, 0.5, 0)
                else
                    GameTooltip:AddLine("  " .. long .. " : " .. v .. suffix, 1, 1, 1)
                end
            end
        end
    end

    GameTooltip:AddLine(" ")
    if not m.quests or #m.quests == 0 then
        GameTooltip:AddLine("Aucune quête suivie.", 0.6, 0.6, 0.6)
    else
        for _, q in ipairs(m.quests) do
            GameTooltip:AddLine(q.title, 1, 0.82, 0)
            for _, obj in ipairs(q.objs) do
                local a, b = obj:match("(%d+)%s*/%s*(%d+)")
                if a and a == b then
                    GameTooltip:AddLine("  " .. obj, 0, 1, 0)       -- objectif terminé
                else
                    GameTooltip:AddLine("  " .. obj, 1, 1, 1)
                end
            end
        end
    end
    GameTooltip:Show()
end

local function NewText(parent, x, y, width, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    if justify == "RIGHT" then
        fs:SetPoint("TOPRIGHT", x, y)
    else
        fs:SetPoint("TOPLEFT", x, y)
    end
    if width then fs:SetWidth(width) end
    fs:SetJustifyH(justify or "LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function CreateRow(i)
    local row = CreateFrame("Frame", nil, mainFrame)
    row:SetSize(WIDTH - 12, ROW_H)
    row:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 6, -HEAD_H - (i - 1) * ROW_H)
    row:EnableMouse(true)

    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.bg:SetColorTexture(1, 1, 1, i % 2 == 0 and 0.04 or 0.02)

    -- ligne 1 : nom (classe) | niveau + XP | morts
    row.name   = NewText(row, 4, -4, 182)
    row.level  = NewText(row, 190, -4, 110)
    row.deaths = NewText(row, -4, -4, 50, "RIGHT")
    -- ligne 2 : or | talents | ressources basses
    row.gold   = NewText(row, 4, -17, 112)
    row.talent = NewText(row, 118, -17, 72)
    row.warn   = NewText(row, -4, -17, 164, "RIGHT")
    -- ligne 3 : barre de vie | sous-zone
    row.hp = CreateFrame("StatusBar", nil, row)
    row.hp:SetSize(180, 10)
    row.hp:SetPoint("TOPLEFT", 4, -31)
    row.hp:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    row.hp:SetMinMaxValues(0, 1)
    row.hp:SetValue(1)
    local hpbg = row.hp:CreateTexture(nil, "BACKGROUND")
    hpbg:SetAllPoints()
    hpbg:SetColorTexture(0, 0, 0, 0.6)
    row.hp.text = row.hp:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.hp.text:SetPoint("CENTER", 0, 0)
    row.zone   = NewText(row, 190, -30, 166)

    row:SetScript("OnEnter", ShowTooltip)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row:Hide()
    return row
end

-- Alerte JcJ (cooldown par joueur)
local function ShowAlert(name, zone, bypassCD)
    local now = GetTime()
    if not bypassCD and alertCD[name] and now - alertCD[name] < ALERT_CD then return false end
    alertCD[name] = now

    zone = (zone and zone ~= "") and zone or "zone inconnue"
    ShowBanner(ICON_SWORD .. " ALERTE PVP : " .. name .. " en combat à " .. zone .. " !", 0.45, 0.02, 0.02, SOUND_ALERT)
    Print("|cffff4040ALERTE PVP : " .. name .. " en combat à " .. zone .. " !|r")
    return true
end

local function CreateUI()
    mainFrame = CreateFrame("Frame", "OutlawFrame", UIParent, BACKDROP_TPL)
    mainFrame:SetSize(WIDTH, HEAD_H + ROW_H + 4)
    mainFrame:SetFrameStrata("MEDIUM")
    mainFrame:SetClampedToScreen(true)
    mainFrame:SetMovable(true)
    mainFrame:EnableMouse(true)
    mainFrame:RegisterForDrag("LeftButton")
    mainFrame:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false, edgeSize = 14,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    mainFrame:SetBackdropColor(0.05, 0.05, 0.07, 0.92)
    mainFrame:SetBackdropBorderColor(0.83, 0.63, 0.09, 1)

    mainFrame:SetScript("OnDragStart", function(self) self:StartMoving() end)
    mainFrame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        db.point, db.relPoint, db.x, db.y = point, relPoint, x, y
    end)

    -- Position sauvegardée
    mainFrame:ClearAllPoints()
    if db.point then
        mainFrame:SetPoint(db.point, UIParent, db.relPoint or db.point, db.x or 0, db.y or 0)
    else
        mainFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end

    -- En-tête
    local title = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("TOPLEFT", 10, -9)
    title:SetText("Escouade Outlaw")

    local credit = mainFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    credit:SetPoint("LEFT", title, "RIGHT", 6, -1)
    credit:SetText("Dev par Ludus")

    local collapse = CreateFrame("Button", nil, mainFrame, "UIPanelButtonTemplate")
    collapse:SetSize(20, 18)
    collapse:SetPoint("TOPRIGHT", -6, -5)
    collapse:SetText("-")
    collapse:SetScript("OnClick", function()
        db.collapsed = not db.collapsed
        UpdateUI()
    end)
    mainFrame.collapse = collapse

    local share = CreateFrame("Button", nil, mainFrame, "UIPanelButtonTemplate")
    share:SetSize(100, 18)
    share:SetPoint("RIGHT", collapse, "LEFT", -4, 0)
    share:SetText("Partager Quêtes")
    share:SetScript("OnClick", function() Outlaw_ShareAllQuests() end)
    mainFrame.share = share

    for i = 1, MAX_ROWS do rows[i] = CreateRow(i) end

    -- Bannière d'alerte (au-dessus de la fenêtre)
    banner = CreateFrame("Frame", "OutlawBanner", UIParent, BACKDROP_TPL)
    banner:SetSize(WIDTH, 24)
    banner:SetPoint("BOTTOMLEFT", mainFrame, "TOPLEFT", 0, 2)
    banner:SetFrameStrata("HIGH")
    banner:SetBackdrop({
        bgFile   = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        tile = false, edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    banner:SetBackdropColor(0.45, 0.02, 0.02, 0.95)
    banner:SetBackdropBorderColor(1, 0.2, 0.2, 1)
    banner.text = banner:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    banner.text:SetPoint("CENTER")
    banner.text:SetWidth(WIDTH - 10)
    banner.text:SetTextColor(1, 0.9, 0.9)
    banner.timeLeft = 0
    banner:SetScript("OnUpdate", function(self, elapsed)
        self.timeLeft = self.timeLeft - elapsed
        if self.timeLeft <= 0 then
            self:Hide()
        elseif self.timeLeft < 1 then
            self:SetAlpha(self.timeLeft)
        end
    end)
    banner:Hide()

    -- Rafraîchissement régulier (PV, zone, XP...)
    C_Timer.NewTicker(0.5, function()
        if mainFrame:IsShown() then UpdateUI() end
    end)

    UpdateUI()
end

-------------------------------------------------------------------------------
-- Écran d'accueil (affiché une seule fois, double-clic pour continuer)
-------------------------------------------------------------------------------
-- Texture 1024x1024 : l'image occupe les 572 premières lignes (ratio 1375x768)
local SPLASH_TEX = "Interface\\AddOns\\Outlaw\\Media\\splash.tga"
local SPLASH_W, SPLASH_H = 800, 447
local splash

local function ShowSplash()
    if not splash then
        splash = CreateFrame("Button", "OutlawSplash", UIParent, BACKDROP_TPL)
        splash:SetSize(SPLASH_W + 8, SPLASH_H + 30)
        splash:SetPoint("CENTER", UIParent, "CENTER", 0, 40)
        splash:SetFrameStrata("FULLSCREEN_DIALOG")
        splash:SetBackdrop({
            bgFile   = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = false, edgeSize = 14,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        splash:SetBackdropColor(0, 0, 0, 1)
        splash:SetBackdropBorderColor(0.83, 0.63, 0.09, 1)

        local tex = splash:CreateTexture(nil, "ARTWORK")
        tex:SetTexture(SPLASH_TEX)
        tex:SetTexCoord(0, 1, 0, 572 / 1024)
        tex:SetSize(SPLASH_W, SPLASH_H)
        tex:SetPoint("TOP", splash, "TOP", 0, -4)

        local hint = splash:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        hint:SetPoint("BOTTOM", splash, "BOTTOM", 0, 8)
        hint:SetText("Double-cliquez sur l'image pour continuer")

        local credit = splash:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        credit:SetPoint("BOTTOMRIGHT", splash, "BOTTOMRIGHT", -10, 9)
        credit:SetText("Dev par Ludus")

        splash:RegisterForClicks("LeftButtonUp")
        splash:SetScript("OnDoubleClick", function(self)
            self:Hide()
            db.splashSeen = true          -- ne sera plus affiché automatiquement
            if mainFrame then mainFrame:Show() end
        end)
    end
    splash:Show()
end

-------------------------------------------------------------------------------
-- Partage des quêtes
-------------------------------------------------------------------------------
function Outlaw_ShareAllQuests()
    if testMode then Print("Mode test : partage désactivé."); return end
    if not IsInGroup() then Print("Vous n'êtes pas dans un groupe."); return end

    local selected = GetQuestLogSelection()
    ExpandQuestHeader(0)  -- déplie toutes les catégories pour voir toutes les quêtes

    -- 1) repère les quêtes partageables
    local pushable = {}
    for i = 1, GetNumQuestLogEntries() do
        local _, _, _, isHeader = GetQuestLogTitle(i)
        if not isHeader then
            SelectQuestLogEntry(i)
            if GetQuestLogPushable() then pushable[#pushable + 1] = i end
        end
    end
    if selected and selected > 0 then SelectQuestLogEntry(selected) end

    if #pushable == 0 then
        Print("0 quête partageable.")
        return
    end

    -- 2) partage espacé (le serveur limite les invitations trop rapprochées)
    for k, idx in ipairs(pushable) do
        C_Timer.After((k - 1) * 0.6, function()
            SelectQuestLogEntry(idx)
            if GetQuestLogPushable() then QuestLogPushQuest() end
            if k == #pushable then
                if selected and selected > 0 then SelectQuestLogEntry(selected) end
                Print(#pushable .. " quête(s) partagée(s) avec le groupe.")
            end
        end)
    end
end

-------------------------------------------------------------------------------
-- Réception des messages d'addon
-------------------------------------------------------------------------------
local function OnAddonMessage(prefix, text, channel, sender)
    if prefix ~= PREFIX or not sender then return end
    local name = Ambiguate and Ambiguate(sender, "short") or sender
    if name == me then return end

    local cmd, a, b, c, d, e, f, g, h = strsplit("^", text)

    if cmd == "S" then
        local dd = GetData(name)
        dd.level, dd.xp, dd.money = tonumber(a), tonumber(b), tonumber(c)
        dd.talents, dd.deaths = tonumber(d), tonumber(e)
        if f and f ~= "" then dd.class = f end
        dd.sub, dd.zone = g, h
    elseif cmd == "R" then
        GetData(name).res = {
            food = tonumber(a) or -1, drink = tonumber(b) or -1, ammo = tonumber(c) or -1,
            shards = tonumber(d) or -1, dura = tonumber(e) or -1,
        }
    elseif cmd == "QC" then
        GetData(name).quests = {}
    elseif cmd == "Q" then
        local dd = GetData(name)
        local objs = {}
        if b and b ~= "" then
            for o in string.gmatch(b, "[^~]+") do objs[#objs + 1] = o end
        end
        dd.quests[#dd.quests + 1] = { title = a or "?", objs = objs }
    elseif cmd == "RD" then
        db.deaths[me] = 0
        ScheduleStatus()
        Print(name .. " a remis les compteurs de morts à zéro.")
    elseif cmd == "PVP" then
        if a then ShowAlert(a, b) end
    elseif cmd == "K" then
        -- fusion d'une entrée KOS reçue (on garde les valeurs les plus hautes)
        if a and a ~= "" and a ~= me then
            local en = KOSEntry(a)
            if b and b ~= "" then en.class = b end
            if e and e ~= "" then en.race = e end
            local lvl = tonumber(c)
            if lvl and lvl > 0 and lvl > (en.level or 0) then en.level = lvl end
            en.kills = math.max(en.kills or 0, tonumber(f) or 0)
            en.attacks = math.max(en.attacks or 0, tonumber(g) or 0)
            en.last = time()
            en.by = en.by or name
        end
    elseif cmd == "KS" then
        if a then CheckKOS(a, nil, name, b) end
    end
    UpdateUI()
end

-------------------------------------------------------------------------------
-- Détection JcJ sauvage
-------------------------------------------------------------------------------
-- Sur le client WoW Forever, le journal de combat (COMBAT_LOG_EVENT_UNFILTERED)
-- est réservé à l'interface Blizzard : un addon qui l'enregistre provoque
-- l'avertissement "action bloquée". Outlaw ne l'utilise donc jamais. Il examine
-- toutes les 0,5 s les joueurs ennemis visibles (cibles du groupe, survol,
-- barres de nom) et regarde qui ils ciblent.

-- Joueur ennemi de l'autre faction (un duel oppose deux joueurs de la même
-- faction : il est donc exclu d'office)
local function IsEnemyPlayer(unit)
    if not (UnitExists(unit) and Open(UnitIsPlayer(unit)) and Open(UnitCanAttack("player", unit))) then return false end
    local theirs, mine = Open(UnitFactionGroup(unit)), UnitFactionGroup("player")
    return theirs ~= nil and theirs ~= mine
end

-- Unité à examiner -> membre du groupe qui la cible (nil : personne)
local SCAN_OWNED = {
    target = "player", party1target = "party1", party2target = "party2",
    party3target = "party3", party4target = "party4",
}
local SCAN_OTHER = { "mouseover", "targettarget" }
local MAX_PLATES = 40

-- Un membre du groupe est en combat contre un joueur ennemi
local function OnEngaged(memberName, enemyGUID, enemyName, attacked)
    if attacked then
        RecordEnemy(enemyGUID, enemyName, false)   -- avis de recherche
        if memberName == me then
            lastAttacker = { guid = enemyGUID, name = enemyName, t = GetTime() }
        end
    end
    local zone = CurrentSubZone()
    if ShowAlert(memberName, zone) and memberName == me then
        Send("PVP^" .. Clean(me) .. "^" .. Clean(zone))   -- prévient les membres éloignés
    end
end

local scanned = {}
local function ExamineEnemy(unit, owner)
    if not IsEnemyPlayer(unit) then return end
    local guid = Open(UnitGUID(unit))
    if not guid or scanned[guid] then return end
    scanned[guid] = true

    local enemyName = ShortName(Open(UnitName(unit)))
    if not enemyName then return end
    CheckKOS(enemyName, unit)
    if not Open(UnitAffectingCombat(unit)) then return end

    -- L'ennemi cible un membre du groupe : ce membre est attaqué
    local victim = groupGUIDs[Open(UnitGUID(unit .. "target")) or ""]
    if victim then
        OnEngaged(victim, guid, enemyName, true)
        return
    end
    -- Un membre en combat cible cet ennemi : il l'attaque
    if owner and Open(UnitAffectingCombat(owner)) then
        local attacker = Open(UnitName(owner))
        if attacker then OnEngaged(attacker, guid, enemyName, false) end
    end
end

local function ScanEnemies()
    if not db or testMode then return end
    wipe(scanned)
    for unit, owner in pairs(SCAN_OWNED) do ExamineEnemy(unit, owner) end
    for _, unit in ipairs(SCAN_OTHER) do ExamineEnemy(unit, nil) end
    for i = 1, MAX_PLATES do
        local unit = "nameplate" .. i
        if UnitExists(unit) then ExamineEnemy(unit, nil) end
    end
end

-------------------------------------------------------------------------------
-- Événements
-------------------------------------------------------------------------------
local handlers = {}

function handlers.ADDON_LOADED(addon)
    if addon ~= "Outlaw" then return end
    OutlawDB = OutlawDB or {}
    db = OutlawDB
    db.deaths = db.deaths or {}
    db.history = db.history or {}
    db.kos = db.kos or {}
    if db.collapsed == nil then db.collapsed = false end
    me = UnitName("player") or me
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        C_ChatInfo.RegisterAddonMessagePrefix(PREFIX)
    elseif RegisterAddonMessagePrefix then
        RegisterAddonMessagePrefix(PREFIX)
    end
    CreateUI()
    -- détection JcJ et avis de recherche ; une erreur ne doit pas spammer toutes les 0,5 s
    C_Timer.NewTicker(0.5, function() pcall(ScanEnemies) end)
end

function handlers.PLAYER_ENTERING_WORLD()
    me = UnitName("player") or me
    readyAt = GetTime() + 10
    RebuildGroupCache()
    selfQuests = CollectMyQuests()
    selfRes = CollectMyResources()
    lastGroupSize = GetNumGroupMembers()
    ScheduleStatus()
    ScheduleQuests(true)
    ScheduleResources(true)
    UpdateUI()
    if not db.splashSeen then ShowSplash() end   -- première ouverture
end

local pendingKOSSync = false
function handlers.GROUP_ROSTER_UPDATE()
    RebuildGroupCache()
    ScheduleStatus()
    ScheduleQuests(true)      -- présente nos quêtes aux nouveaux arrivants
    ScheduleResources(true)
    local size = GetNumGroupMembers()
    if size > lastGroupSize and not pendingKOSSync then
        pendingKOSSync = true   -- partage la liste KOS avec le nouveau membre
        C_Timer.After(4, function() pendingKOSSync = false; SyncKOS() end)
    end
    lastGroupSize = size
    UpdateUI()
end

function handlers.PLAYER_DEAD()
    db.deaths[me] = (db.deaths[me] or 0) + 1
    local entry = { t = time(), name = me, zone = CurrentSubZone() }

    -- tué par un joueur ennemi ?
    if lastAttacker and GetTime() - lastAttacker.t <= KILLER_WINDOW then
        local killer = ShortName(lastAttacker.name)
        entry.killer = killer
        RecordEnemy(lastAttacker.guid, lastAttacker.name, true)
        Print("Tué par |cffb048f8" .. (killer or "?") .. "|r. Ajouté à l'avis de recherche.")
    end
    lastAttacker = nil

    table.insert(db.history, entry)
    while #db.history > 50 do table.remove(db.history, 1) end
    BroadcastStatus()
    UpdateUI()
end

local function OnStatusChange() ScheduleStatus(); UpdateUI() end
handlers.PLAYER_XP_UPDATE         = OnStatusChange
handlers.PLAYER_LEVEL_UP          = OnStatusChange
handlers.PLAYER_MONEY             = OnStatusChange
handlers.CHARACTER_POINTS_CHANGED = OnStatusChange
handlers.ZONE_CHANGED             = OnStatusChange
handlers.ZONE_CHANGED_INDOORS     = OnStatusChange
handlers.ZONE_CHANGED_NEW_AREA    = OnStatusChange

local function OnQuestChange() ScheduleQuests(false) end
handlers.QUEST_WATCH_UPDATE      = OnQuestChange
handlers.QUEST_LOG_UPDATE        = OnQuestChange
handlers.UNIT_QUEST_LOG_CHANGED  = OnQuestChange
handlers.UI_INFO_MESSAGE         = OnQuestChange

local function OnResourceChange() ScheduleResources(false) end
handlers.BAG_UPDATE                   = OnResourceChange
handlers.UPDATE_INVENTORY_DURABILITY  = OnResourceChange
handlers.PLAYER_EQUIPMENT_CHANGED     = OnResourceChange
handlers.GET_ITEM_INFO_RECEIVED       = OnResourceChange

handlers.UNIT_HEALTH           = CheckHealth
handlers.UNIT_HEALTH_FREQUENT  = CheckHealth

-- Repérage des joueurs KOS
function handlers.PLAYER_TARGET_CHANGED() CheckUnitKOS("target") end
function handlers.UPDATE_MOUSEOVER_UNIT() CheckUnitKOS("mouseover") end
function handlers.NAME_PLATE_UNIT_ADDED(unit) CheckUnitKOS(unit) end

handlers.CHAT_MSG_ADDON = OnAddonMessage

-- Jamais COMBAT_LOG_EVENT_UNFILTERED : réservé à Blizzard sur WoW Forever.
local events = CreateFrame("Frame")
for event in pairs(handlers) do
    pcall(events.RegisterEvent, events, event)   -- ignore un événement inconnu de ce client
end
events:SetScript("OnEvent", function(_, event, ...)
    if not db and event ~= "ADDON_LOADED" then return end   -- attend le chargement de OutlawDB
    local fn = handlers[event]
    if fn then fn(...) end
end)

-------------------------------------------------------------------------------
-- Commandes slash
-------------------------------------------------------------------------------
local function ResetDeaths()
    if testMode then
        for _, m in ipairs(TEST_MEMBERS) do m.deaths = 0 end
    else
        db.deaths[me] = 0
        for _, d in pairs(data) do d.deaths = 0 end
        Send("RD")
        BroadcastStatus()
    end
    Print("Compteurs de morts remis à zéro.")
    UpdateUI()
end

local function ToggleTest()
    testMode = not testMode
    if testMode then
        Print("Mode test activé (groupe simulé). Retapez /outlaw test pour quitter.")
        mainFrame:Show()
        UpdateUI()
        ShowAlert("Aldric", "Mine de Goldshire", true)
    else
        Print("Mode test désactivé.")
        banner:Hide()
        RebuildGroupCache()
        UpdateUI()
    end
end

-- "jean" -> "Jean" (les noms de personnages commencent par une majuscule)
local function NormalizeName(n)
    n = n and n:match("^%s*(.-)%s*$")
    if not n or n == "" then return nil end
    if db.kos[n] then return n end
    return n:sub(1, 1):upper() .. n:sub(2):lower()
end

local function KOSCommand(args)
    local sub, arg = (args or ""):match("^(%S*)%s*(.-)$")
    sub = (sub or ""):lower()

    if sub == "" or sub == "list" or sub == "liste" then
        local list = {}
        for name, e in pairs(db.kos) do list[#list + 1] = { name = name, e = e } end
        if #list == 0 then Print("Avis de recherche vide."); return end
        table.sort(list, function(x, y) return (x.e.last or 0) > (y.e.last or 0) end)
        Print("|cffb048f8Avis de recherche|r (" .. #list .. ") :")
        for i = 1, math.min(#list, 20) do
            local name, e = list[i].name, list[i].e
            local lvl = (e.level and e.level > 0) and (" " .. e.level) or ""
            local when = e.last and date("%d/%m %H:%M", e.last) or "?"
            DEFAULT_CHAT_FRAME:AddMessage(string.format("  |c%s%s|r (%s%s) - tué %dx, attaqué %dx - %s, %s",
                ClassHex(e.class), name, ClassName(e.class), lvl, e.kills or 0, e.attacks or 0,
                e.zone or "?", when))
        end
        if #list > 20 then DEFAULT_CHAT_FRAME:AddMessage("  ... et " .. (#list - 20) .. " autre(s).") end

    elseif sub == "add" or sub == "ajouter" then
        local name, unit = NormalizeName(arg), nil
        if not name then
            if UnitExists("target") and UnitIsPlayer("target") then
                name, unit = ShortName(UnitName("target")), "target"
            else
                Print("Usage : /outlaw kos add <nom>  (ou ciblez un joueur)")
                return
            end
        end
        local e = KOSEntry(name)
        e.last = time()
        if unit then
            FillFromGUID(e, UnitGUID(unit))
            local lvl = UnitLevel(unit)
            if lvl and lvl > 0 then e.level = lvl end
            e.zone = CurrentSubZone()
        end
        Print("|cffb048f8" .. name .. "|r ajouté à l'avis de recherche.")
        SendKOS(name)

    elseif sub == "del" or sub == "suppr" or sub == "remove" then
        local name = NormalizeName(arg)
        if name and db.kos[name] then
            db.kos[name] = nil
            Print(name .. " retiré de l'avis de recherche.")
        else
            Print("Joueur introuvable dans l'avis de recherche.")
        end

    elseif sub == "clear" or sub == "vider" then
        wipe(db.kos)
        Print("Avis de recherche vidé.")

    else
        Print("Usage : /outlaw kos [liste | add <nom> | del <nom> | clear]")
    end
end

SLASH_OUTLAW1 = "/outlaw"
SlashCmdList["OUTLAW"] = function(msg)
    if not mainFrame then return end
    local raw = (msg or ""):match("^%s*(.-)%s*$")
    local cmd, rest = raw:match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()

    if cmd == "" then
        mainFrame:SetShown(not mainFrame:IsShown())
    elseif cmd == "reset" then
        mainFrame:ClearAllPoints()
        mainFrame:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
        db.point, db.relPoint, db.x, db.y = "CENTER", "CENTER", 0, 0
        mainFrame:Show()
        Print("Fenêtre recentrée.")
    elseif cmd == "test" then
        ToggleTest()
    elseif cmd == "resetdeaths" then
        ResetDeaths()
    elseif cmd == "kos" then
        KOSCommand(rest)
    elseif cmd == "splash" then
        ShowSplash()
    else
        Print("Commandes : /outlaw (afficher/masquer), reset, test, resetdeaths, kos [liste|add|del|clear], splash")
        Print("Dev par Ludus")
    end
end
