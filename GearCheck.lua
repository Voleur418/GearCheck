--[[
    GearCheck - scan all your bags and sort armor by set (AF1 / AF2 / Nyzul / custom)
    Author : Voleur
    Version: 26.11.6

    Changelog
        26.11.6  SMN Relic +1 ("Smn.") detected. Extra abbreviations can be added
                 in gearsets.lua (AF1_short / AF2_short). Abbreviation fallback
                 when an item has no job info. New debug command: //sc item <text>.
        26.11.5  Pieces stored on a slip show where they are on the set line,
                 e.g. "Body NQ (S06)" = on Storage Slip 06.
        26.11.4  Reads Porter Moogle storage slips (live, via Windower's slips lib).
                 Ignores "-1" (ragged) relic pieces, they are upgrade materials.
        26.11.3  Clearer report: every slot shown on the set line with a color
                 tag (+1/+2 green, NQ white, -- red). Legend line at the top.
        26.11.2  Better +1/+2 detection: checks both short and long names,
                 strips "pair of / set of / suit of", and matches abbreviated
                 short names (Drn., Ftr., Wym. ...) against the job's AF1/AF2.
                 Shows how many +1/+2 pieces each set has.
                 New command: //sc check (list single-job armor not matched).
        26.11.1  First version.

    Commands (//setcheck or //sc):
        //sc                  current character, every set you own at least 1 piece of
        //sc af1|af2|nyzul|salvage|custom   filter by category (several allowed)
        //sc drg thf ...      filter by job
        //sc detail          list each piece + which bag it is in
        //sc missing         only incomplete sets
        //sc full            only complete sets (5/5)
        //sc empty           also show sets with 0/5
        //sc all             current char + every character saved by findall
        //sc <name>          one character from findall data
        //sc chars           list characters found in findall data
        //sc check           list job armor in your bags that matched no set
        //sc item <text>     debug: show name / jobs / set for items containing <text>
        //sc export          also write the report to SetCheck/data/
        //sc help
    Options can be combined, e.g.  //sc all af2 missing detail
]]

_addon.name     = 'GearCheck'
_addon.author   = 'Voleur'
_addon.version  = '26.11.6'
_addon.commands = {'gearcheck', 'setcheck', 'gc', 'sc'}

local res      = require('resources')
local gearsets = require('gearsets')
local ok_slips, slips = pcall(require, 'slips')
if not ok_slips then slips = nil end

-- Chat colors
local C_HEAD    = 207
local C_FULL    = 158
local C_PART    = 8
local C_DETAIL  = 160
local C_MISSING = 167
local C_INFO    = 8
local C_PLUS    = 158   -- +1 / +2 piece
local C_NQ      = 160   -- base (NQ) piece

-- Inline color: text in color c, then back to the line color `back`
local function col(text, c, back)
    return string.char(0x1F, c) .. text .. string.char(0x1F, back or C_PART)
end

-- Remove inline color codes (for the export file)
local function strip_colors(s)
    return (s:gsub('\31.', ''):gsub('\30.', ''))
end

-- Main armor slots (res slot ids)
local SLOTS = {
    { id = 4, name = 'Head'  },
    { id = 5, name = 'Body'  },
    { id = 6, name = 'Hands' },
    { id = 7, name = 'Legs'  },
    { id = 8, name = 'Feet'  },
}

-- Bags read from windower.ffxi.get_items() (key -> short label)
local BAGS = {
    { key = 'inventory', label = 'Inv'     },
    { key = 'wardrobe',  label = 'Ward'    },
    { key = 'wardrobe2', label = 'Ward2'   },
    { key = 'wardrobe3', label = 'Ward3'   },
    { key = 'wardrobe4', label = 'Ward4'   },
    { key = 'wardrobe5', label = 'Ward5'   },
    { key = 'wardrobe6', label = 'Ward6'   },
    { key = 'wardrobe7', label = 'Ward7'   },
    { key = 'wardrobe8', label = 'Ward8'   },
    { key = 'safe',      label = 'Safe'    },
    { key = 'safe2',     label = 'Safe2'   },
    { key = 'storage',   label = 'Storage' },
    { key = 'locker',    label = 'Locker'  },
    { key = 'satchel',   label = 'Satchel' },
    { key = 'sack',      label = 'Sack'    },
    { key = 'case',      label = 'Case'    },
}
local BAG_LABEL = {}
for _, b in ipairs(BAGS) do BAG_LABEL[b.key] = b.label end

-- findall bags we never want to count
local SKIP_BAGS = { ['temporary'] = true, ['key items'] = true, ['keyitems'] = true }

local FINDALL_DIR = windower.addon_path .. '../findall/data/'

---------------------------------------------------------------------------
-- Set list + item index (built once, on first use)
---------------------------------------------------------------------------
local set_list    = {}   -- { cat, job, name, word, jobs = {jid=true} }
local by_first    = {}   -- first word (lower) -> set index
local sets_by_job = {}   -- job id -> list of AF1/AF2 set indices
local id_map      = {}   -- item id -> { set = index, slot = slot id }
local index_done  = false

local JOB_ID = {}
for jid, job in pairs(res.jobs) do
    if job.ens then JOB_ID[job.ens:upper()] = jid end
end

local function add_set(cat, job, name, prefixes)
    set_list[#set_list + 1] = { cat = cat, job = job, name = name, word = prefixes[1]:lower(), jobs = {} }
    local idx = #set_list
    for _, p in ipairs(prefixes) do
        by_first[p:lower()] = idx
        by_first[(p:lower():gsub("['\226\128\153`]", ''))] = idx
    end
    if job and JOB_ID[job] then
        local jid = JOB_ID[job]
        set_list[idx].jobs[jid] = true
        sets_by_job[jid] = sets_by_job[jid] or {}
        table.insert(sets_by_job[jid], idx)
    end
end

-- Full word + any extra short prefixes from gearsets.AF1_short / AF2_short
local function af_prefixes(word, shorts)
    local t = { word }
    for _, s in ipairs(shorts or {}) do t[#t + 1] = s end
    return t
end

local function build_sets()
    local s1, s2 = gearsets.AF1_short or {}, gearsets.AF2_short or {}
    for _, job in ipairs(gearsets.job_order) do
        if gearsets.AF1[job] then add_set('AF1', job, gearsets.AF1[job], af_prefixes(gearsets.AF1[job], s1[job])) end
    end
    for _, job in ipairs(gearsets.job_order) do
        if gearsets.AF2[job] then add_set('AF2', job, gearsets.AF2[job], af_prefixes(gearsets.AF2[job], s2[job])) end
    end
    for _, s in ipairs(gearsets.Nyzul or {}) do add_set('Nyzul', nil, s.name, s.prefixes) end
    for _, s in ipairs(gearsets.Salvage or {}) do add_set('Salvage', nil, s.name, s.prefixes) end
    for _, s in ipairs(gearsets.custom or {}) do add_set('Custom', nil, s.name, s.prefixes) end
end

-- Return true if a res "set" (S{} or array) contains value v
local function has(set, v)
    if type(set) ~= 'table' then return false end
    if set[v] == true then return true end
    for _, x in pairs(set) do if x == v then return true end end
    return false
end

local function main_slot(item)
    for _, s in ipairs(SLOTS) do
        if has(item.slots, s.id) then return s.id end
    end
    return nil
end

-- List of job ids an item can be worn by
local function item_jobs(item)
    local t = {}
    if type(item.jobs) == 'table' then
        for k, v in pairs(item.jobs) do
            local jid = (v == true) and k or v
            if type(jid) == 'number' then t[#t + 1] = jid end
        end
    end
    return t
end

-- Clean a name: lower case, remove "pair of", "set of", "suit of", "a", "an"
local function clean_name(n)
    n = (n or ''):lower()
    n = n:gsub('^an? ', '')
    n = n:gsub('^pair of ', ''):gsub('^set of ', ''):gsub('^suit of ', '')
    return n
end

-- True if abbreviation `a` (e.g. "drn") fits full word `f` (e.g. "drachen"):
-- same first letter and every letter of `a` appears in `f`, in order.
local function abbrev_fits(a, f)
    a = a:gsub('[^%a]', '')
    f = f:gsub('[^%a]', '')
    if #a < 2 or a:sub(1, 1) ~= f:sub(1, 1) then return false end
    local pos = 1
    for i = 1, #a do
        local found = f:find(a:sub(i, i), pos, true)
        if not found then return false end
        pos = found + 1
    end
    return true
end

-- Find which set (if any) an armor item belongs to
local function match_item(item)
    local names = { clean_name(item.enl), clean_name(item.en) }

    -- 1) Exact first word (works for full names, any +1/+2)
    for _, n in ipairs(names) do
        local first = n:match('^(%S+)')
        if first then
            local plain = first:gsub("['\226\128\153`]", '')
            local hit = by_first[first] or by_first[plain] or by_first[plain:gsub('%.$', '')]
            if hit then return hit end
        end
    end

    -- 2) Abbreviated short name ("drn. armet +1"): only for single-job items,
    --    compared against that job's AF1/AF2 words.
    local jobs = item_jobs(item)
    if #jobs == 1 and sets_by_job[jobs[1]] then
        for _, n in ipairs(names) do
            local first = n:match('^(%S+)')
            if first and first:sub(-1) == '.' then
                for _, si in ipairs(sets_by_job[jobs[1]]) do
                    if abbrev_fits(first, set_list[si].word) then return si end
                end
            end
        end
    end

    -- 3) Job info missing or odd: accept the abbreviation only if exactly
    --    one AF1/AF2 set fits it (avoids wrong guesses).
    if #jobs ~= 1 then
        for _, n in ipairs(names) do
            local first = n:match('^(%S+)')
            if first and first:sub(-1) == '.' then
                local hit, hits = nil, 0
                for si, set in ipairs(set_list) do
                    if set.job and abbrev_fits(first, set.word) then hit, hits = si, hits + 1 end
                end
                if hits == 1 then return hit end
            end
        end
    end
    return nil
end

local function build_index()
    if index_done then return end
    build_sets()
    for id, item in pairs(res.items) do
        if item.category == 'Armor' and item.slots then
            local slot = main_slot(item)
            -- Skip "-1" (ragged) relic pieces: upgrade materials, not wearable gear
            local raw = (item.en or '') .. ' ' .. (item.enl or '')
            if slot and not raw:find('%-1') then
                local si = match_item(item)
                if si then
                    id_map[id] = { set = si, slot = slot }
                    -- Collect jobs from items (used for Nyzul/custom display + job filter)
                    for _, jid in ipairs(item_jobs(item)) do set_list[si].jobs[jid] = true end
                end
            end
        end
    end
    index_done = true
end

-- Returns the upgrade level of an item (0 = NQ, 1 = +1, 2 = +2)
local function plus_level(id)
    local it = res.items[id]
    local n = it and ((it.en or '') .. ' ' .. (it.enl or '')) or ''
    return tonumber(n:match('%+(%d)')) or 0
end

---------------------------------------------------------------------------
-- Scanning
---------------------------------------------------------------------------
-- found[set index][slot id] = list of { id, bag }
local function add_found(found, id, bag)
    local m = id_map[id]
    if not m then return end
    found[m.set] = found[m.set] or {}
    found[m.set][m.slot] = found[m.set][m.slot] or {}
    table.insert(found[m.set][m.slot], { id = id, bag = bag })
end

-- Calls fn(id, bag_label) for every item in the current character's bags
local function each_live_item(fn)
    local items = windower.ffxi.get_items()
    if not items then return end
    for _, b in ipairs(BAGS) do
        local bag = items[b.key]
        if type(bag) == 'table' then
            for k, it in pairs(bag) do
                if type(k) == 'number' and type(it) == 'table' and it.id and it.id ~= 0 then
                    fn(it.id, b.label)
                end
            end
        end
    end
end

-- Calls fn(id, label) for every item stored on the player's storage slips
local function each_slip_item(fn)
    if not slips or not slips.get_player_items then return end
    local ok, player_slips = pcall(slips.get_player_items)
    if not ok or type(player_slips) ~= 'table' then return end
    for slip_id, list in pairs(player_slips) do
        local n = slips.get_slip_number_by_id and slips.get_slip_number_by_id(slip_id)
        local label = n and ('Slip %02d'):format(n) or 'Slip'
        if type(list) == 'table' then
            for k, id in pairs(list) do
                if type(k) == 'number' and type(id) == 'number' then fn(id, label) end
            end
        end
    end
end

local function scan_live()
    local found = {}
    each_live_item(function(id, bag) add_found(found, id, bag) end)
    each_slip_item(function(id, bag) add_found(found, id, bag) end)
    return found
end

-- Read a findall save file (data/<name>.lua). Returns nil if unreadable.
local function scan_findall(name)
    local path = FINDALL_DIR .. name .. '.lua'
    if not windower.file_exists(path) then return nil end
    local chunk = loadfile(path)
    if not chunk then return nil end
    setfenv(chunk, {})
    local ok, data = pcall(chunk)
    if not ok or type(data) ~= 'table' then return nil end

    local found = {}
    for bagkey, contents in pairs(data) do
        local key = tostring(bagkey):lower()
        if type(contents) == 'table' and not SKIP_BAGS[key] then
            -- Unknown keys (e.g. findall's "slip 06") are shown capitalized
            local label = BAG_LABEL[key] or (key:sub(1, 1):upper() .. key:sub(2))
            for id in pairs(contents) do
                local nid = tonumber(id)
                if nid then add_found(found, nid, label) end
            end
        end
    end
    return found
end

local function findall_chars()
    local list = {}
    if not windower.dir_exists(FINDALL_DIR) then return list end
    for _, f in ipairs(windower.get_dir(FINDALL_DIR) or {}) do
        local n = f:match('^(.+)%.lua$')
        if n then list[#list + 1] = n end
    end
    table.sort(list)
    return list
end

---------------------------------------------------------------------------
-- Report
---------------------------------------------------------------------------
local function jobs_text(set)
    if set.job then return set.job end
    local t = {}
    for _, j in ipairs(gearsets.job_order) do
        if JOB_ID[j] and set.jobs[JOB_ID[j]] then t[#t + 1] = j end
    end
    return #t > 0 and table.concat(t, '/') or '?'
end

local function item_name(id)
    local it = res.items[id]
    return it and (it.en or it.enl) or ('#' .. id)
end

-- Builds the report as a list of { color, text } lines
local function build_report(charname, found, opt)
    local lines = {}
    local function out(c, t) lines[#lines + 1] = { c, t } end

    out(C_HEAD, ('===== %s ====='):format(charname))
    out(C_INFO, 'Legend: ' .. col('+1', C_PLUS, C_INFO) .. ' upgraded   ' ..
        col('*', C_FULL, C_INFO) .. ' owned   ' .. col('+1/NQ', C_MISSING, C_INFO) .. ' both versions   ' .. col('--', C_MISSING, C_INFO) .. ' missing   ' ..
        col('(S06)', C_DETAIL, C_INFO) .. ' on storage slip 06')
    local cur_cat, shown = nil, 0
    local stats = {}

    for i, set in ipairs(set_list) do
        local cat_ok = (next(opt.cats) == nil) or opt.cats[set.cat]
        local job_ok = (next(opt.jobs) == nil)
        if not job_ok then
            for jid in pairs(opt.jobs) do if set.jobs[jid] then job_ok = true end end
        end

        if cat_ok and job_ok then
            local owned = found[i] or {}
            local count, tags, missing, upgraded = 0, {}, {}, 0
            for _, s in ipairs(SLOTS) do
                local tag
                if owned[s.id] then
                    count = count + 1
                    -- Show the best version owned in this slot.
                    -- At equal level, prefer a copy that is NOT on a slip.
                    local best, best_bag = -1, nil
                    for _, p in ipairs(owned[s.id]) do
                        local lvl     = plus_level(p.id)
                        local on_slip = p.bag:lower():find('^slip') ~= nil
                        local cur_on_slip = best_bag and best_bag:lower():find('^slip') ~= nil
                        if lvl > best or (lvl == best and cur_on_slip and not on_slip) then
                            best, best_bag = lvl, p.bag
                        end
                    end
                    tag = best > 0 and col('+' .. best, C_PLUS) or col('*', C_FULL)
                    if best > 0 then upgraded = upgraded + 1 end
                    local has_nq = false
                    for _, p in ipairs(owned[s.id]) do
                        if plus_level(p.id) == 0 then has_nq = true end
                    end
                    if best > 0 and has_nq and (set.cat == 'AF1' or set.cat == 'AF2') then
                        tag = col('+' .. best .. '/NQ', C_MISSING)
                    end
                    -- Slip location, e.g. "Slip 06" -> "(S06)"
                    local slip_no = best_bag and best_bag:lower():match('^slip%s*(%d+)')
                    if slip_no then
                        tag = tag .. ' ' .. col(('(S%02d)'):format(tonumber(slip_no)), C_DETAIL)
                    end
                else
                    tag = col('--', C_MISSING)
                    missing[#missing + 1] = s.name
                end
                tags[#tags + 1] = s.name .. ' ' .. tag
            end

            stats[set.cat] = stats[set.cat] or { full = 0, started = 0 }
            if count == 5 then stats[set.cat].full = stats[set.cat].full + 1
            elseif count > 0 then stats[set.cat].started = stats[set.cat].started + 1 end

            local show = (count > 0 or opt.empty)
            if opt.missing and count == 5 then show = false end
            if opt.full and count < 5 then show = false end

            if show then
                if set.cat ~= cur_cat then
                    cur_cat = set.cat
                    out(C_HEAD, ('-- %s --'):format(set.cat))
                end
                local cnt  = ('%d/5'):format(count)
                local line = col(('[%s] '):format(set.cat), C_DETAIL, C_PART)
                    .. col(jobs_text(set):sub(1, 11), C_HEAD, C_PART) .. ' '
                    .. col(set.name, count == 5 and C_FULL or C_INFO, C_PART) .. ' '
                    .. (count == 5 and col(cnt, C_FULL) or count == 0 and col(cnt, C_MISSING) or cnt)
                    .. '   ' .. table.concat(tags, '  ')
                out(C_PART, line)

                if opt.detail then
                    for _, s in ipairs(SLOTS) do
                        local pieces = owned[s.id]
                        if pieces then
                            local t = {}
                            for _, p in ipairs(pieces) do
                                t[#t + 1] = ('%s (%s)'):format(item_name(p.id), p.bag)
                            end
                            out(C_DETAIL, ('      %-5s: %s'):format(s.name, table.concat(t, ', ')))
                        else
                            out(C_MISSING, ('      %-5s: --'):format(s.name))
                        end
                    end
                end
                shown = shown + 1
            end
        end
    end

    if shown == 0 then out(C_INFO, '  (no matching set pieces found)') end

    -- Summary per category
    local sum = {}
    for _, cat in ipairs({'AF1', 'AF2', 'Nyzul', 'Salvage', 'Custom'}) do
        if stats[cat] and (stats[cat].full + stats[cat].started) > 0 then
            sum[#sum + 1] = ('%s: %d complete, %d started'):format(cat, stats[cat].full, stats[cat].started)
        end
    end
    if #sum > 0 then out(C_HEAD, '  ' .. table.concat(sum, ' | ')) end
    return lines
end

local function print_lines(lines)
    for _, l in ipairs(lines) do windower.add_to_chat(l[1], l[2]) end
end

local function export_lines(all_lines)
    local dir = windower.addon_path .. 'data/'
    if not windower.dir_exists(dir) then windower.create_dir(dir) end
    local fname = 'setcheck_' .. os.date('%Y-%m-%d_%H%M') .. '.txt'
    local f = io.open(dir .. fname, 'w')
    if not f then
        windower.add_to_chat(C_MISSING, 'SetCheck: could not write ' .. fname)
        return
    end
    for _, l in ipairs(all_lines) do f:write(strip_colors(l[2]), '\n') end
    f:close()
    windower.add_to_chat(C_INFO, 'SetCheck: report saved to data/' .. fname)
end

-- //sc check : single-job head/body/hands/legs/feet armor (lv 50+) that matched no set.
-- Useful to spot an AF/Relic piece whose name the addon does not recognize.
local function check_unmatched()
    local seen, count = {}, 0
    windower.add_to_chat(C_HEAD, 'SetCheck: single-job armor not matched to any set:')
    local function check(id, bag)
        if seen[id] or id_map[id] then return end
        seen[id] = true
        local it = res.items[id]
        if not it or it.category ~= 'Armor' or not main_slot(it) then return end
        if ((it.en or '') .. ' ' .. (it.enl or '')):find('%-1') then return end
        local jobs = item_jobs(it)
        if #jobs ~= 1 or (it.level or 0) < 50 then return end
        local job = res.jobs[jobs[1]] and res.jobs[jobs[1]].ens or '?'
        windower.add_to_chat(C_DETAIL, ('  [%s] %s  /  %s  (id %d, %s)'):format(
            job, it.en or '?', it.enl or '?', id, bag))
        count = count + 1
    end
    each_live_item(check)
    each_slip_item(check)
    if count == 0 then windower.add_to_chat(C_INFO, '  (nothing - everything matched)') end
end

-- //sc item <text> : show how SetCheck sees every item in your bags/slips
-- whose name contains <text> (debug helper).
local function debug_items(text)
    text = text:lower()
    local seen, count = {}, 0
    windower.add_to_chat(C_HEAD, ('SetCheck: items matching "%s":'):format(text))
    local function show(id, bag)
        if seen[id] then return end
        local it = res.items[id]
        if not it then return end
        local en, enl = it.en or '', it.enl or ''
        if not (en:lower():find(text, 1, true) or enl:lower():find(text, 1, true)) then return end
        seen[id] = true
        local jobs = {}
        for _, jid in ipairs(item_jobs(it)) do
            jobs[#jobs + 1] = res.jobs[jid] and res.jobs[jid].ens or tostring(jid)
        end
        local slot = main_slot(it)
        local m = id_map[id]
        local set = m and (set_list[m.set].cat .. ' ' .. set_list[m.set].name) or col('NO SET', C_MISSING, C_DETAIL)
        windower.add_to_chat(C_DETAIL, ('  %s / %s | id %d | %s | slot %s | jobs %s | %s | %s'):format(
            en, enl, id, it.category or '?', tostring(slot), table.concat(jobs, '/'), set, bag))
        count = count + 1
    end
    each_live_item(show)
    each_slip_item(show)
    if count == 0 then windower.add_to_chat(C_INFO, '  (none found)') end
end

---------------------------------------------------------------------------
-- Commands
---------------------------------------------------------------------------
local function show_help()
    local h = {
        'SetCheck ' .. _addon.version .. ' - //sc [options]',
        '  af1 | af2 | nyzul | salvage | custom   filter category',
        '  <job> (drg, thf, ...)        filter job',
        '  detail   pieces + bag        missing   incomplete only',
        '  full     5/5 only            empty     include 0/5 sets',
        '  all      every findall char  <name>    one findall char',
        '  chars    list findall chars  export    save to data/',
        '  check    list job armor that matched no set',
        '  item <text>  debug: how an item is seen (name, jobs, set)',
    }
    for _, l in ipairs(h) do windower.add_to_chat(C_INFO, l) end
end

windower.register_event('addon command', function(...)
    local args = {...}
    local opt = { cats = {}, jobs = {}, chars = {} }

    for _, a in ipairs(args) do
        local l = a:lower()
        if l == 'help' or l == 'h' then show_help() return
        elseif l == 'chars' then
            local list = findall_chars()
            windower.add_to_chat(C_INFO, 'SetCheck: findall characters: ' ..
                (#list > 0 and table.concat(list, ', ') or '(none - is findall loaded?)'))
            return
        elseif l == 'check' then
            build_index()
            check_unmatched()
            return
        elseif l == 'item' then
            build_index()
            debug_items(table.concat(args, ' ', 2))
            return
        elseif l == 'af1' then opt.cats.AF1 = true
        elseif l == 'af2' or l == 'relic' then opt.cats.AF2 = true
        elseif l == 'nyzul' then opt.cats.Nyzul = true
        elseif l == 'salvage' then opt.cats.Salvage = true
        elseif l == 'custom' then opt.cats.Custom = true
        elseif l == 'detail' or l == 'd' then opt.detail = true
        elseif l == 'missing' or l == 'm' then opt.missing = true
        elseif l == 'full' or l == 'f' then opt.full = true
        elseif l == 'empty' or l == 'e' then opt.empty = true
        elseif l == 'export' or l == 'x' then opt.export = true
        elseif l == 'all' or l == 'a' then opt.all = true
        elseif JOB_ID[a:upper()] then opt.jobs[JOB_ID[a:upper()]] = true
        else opt.chars[#opt.chars + 1] = a:sub(1, 1):upper() .. a:sub(2):lower()
        end
    end

    build_index()

    local player = windower.ffxi.get_player()
    local me = player and player.name or nil
    local all_lines = {}

    local function run(name, found)
        local lines = build_report(name, found, opt)
        print_lines(lines)
        for _, l in ipairs(lines) do all_lines[#all_lines + 1] = l end
    end

    -- Which characters to report
    local targets = {}
    if opt.all then
        if me then targets[#targets + 1] = me end
        for _, n in ipairs(findall_chars()) do
            if n ~= me then targets[#targets + 1] = n end
        end
    elseif #opt.chars > 0 then
        targets = opt.chars
    elseif me then
        targets = { me }
    end

    for _, name in ipairs(targets) do
        if name == me then
            run(name, scan_live())      -- current character: live data
        else
            local found = scan_findall(name)
            if found then
                run(name .. ' (findall)', found)
            else
                windower.add_to_chat(C_MISSING, 'SetCheck: no findall data for ' .. name)
            end
        end
    end

    if opt.export and #all_lines > 0 then export_lines(all_lines) end
end)
