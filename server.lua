local rows = {}
local dirty = {}
local playerCitizen = {}
local lastReport = {}
local pendingLung = {}

local function charId(src)
    local citizenid = exports['nd-pvp-bridge']:GetCharId(src)
    if citizenid then
        playerCitizen[src] = citizenid
        return citizenid
    end
    return playerCitizen[src]
end

local function lastSunday(year, month)
    local day = 31
    while day >= 28 do
        local stamp = os.time({ year = year, month = month, day = day, hour = 12 })
        if os.date('!*t', stamp).wday == 1 then return day end
        day = day - 1
    end
    return 28
end

-- Europe/Berlin calendar date, including EU daylight saving.
local function berlinOffsetSeconds(utc)
    local parts = os.date('!*t', utc)
    local startDay = lastSunday(parts.year, 3)
    local endDay = lastSunday(parts.year, 10)
    local dst = false

    if parts.month > 3 and parts.month < 10 then
        dst = true
    elseif parts.month == 3 then
        dst = parts.day > startDay or (parts.day == startDay and parts.hour >= 1)
    elseif parts.month == 10 then
        dst = parts.day < endDay or (parts.day == endDay and parts.hour < 1)
    end

    return dst and 7200 or 3600
end

local function berlinDate()
    local utc = os.time()
    return os.date('!%Y-%m-%d', utc + berlinOffsetSeconds(utc))
end

local function blankRow()
    return {
        run = Config.StartConstitution,
        drive = Config.StartConstitution,
        shoot = Config.StartConstitution,
        swim = Config.StartConstitution,
        day = berlinDate(),
        runMeters = 0,
        driveMeters = 0,
        shootHits = 0,
        swimMeters = 0,
        diveSeconds = 0,
        runPaid = false,
        drivePaid = false,
        shootPaid = false,
        swimPaid = false,
        divePaid = false,
    }
end

local function resetDay(row)
    local today = berlinDate()
    if row.day == today then return end
    row.day = today
    row.runMeters = 0
    row.driveMeters = 0
    row.shootHits = 0
    row.swimMeters = 0
    row.diveSeconds = 0
    row.runPaid = false
    row.drivePaid = false
    row.shootPaid = false
    row.swimPaid = false
    row.divePaid = false
end

CreateThread(function()
    MySQL.query.await([[
        CREATE TABLE IF NOT EXISTS pvp_fitness (
            citizenid VARCHAR(50) NOT NULL PRIMARY KEY,
            run INT NOT NULL DEFAULT 25,
            drive INT NOT NULL DEFAULT 25,
            shoot INT NOT NULL DEFAULT 25,
            swim INT NOT NULL DEFAULT 25,
            day CHAR(10) NOT NULL,
            run_m INT NOT NULL DEFAULT 0,
            drive_m INT NOT NULL DEFAULT 0,
            shoot_hits INT NOT NULL DEFAULT 0,
            swim_m INT NOT NULL DEFAULT 0,
            dive_s INT NOT NULL DEFAULT 0,
            run_paid TINYINT NOT NULL DEFAULT 0,
            drive_paid TINYINT NOT NULL DEFAULT 0,
            shoot_paid TINYINT NOT NULL DEFAULT 0,
            swim_paid TINYINT NOT NULL DEFAULT 0,
            dive_paid TINYINT NOT NULL DEFAULT 0
        )
    ]])
end)

local function saveRow(citizenid)
    local row = rows[citizenid]
    if not row then return false end
    local ok = pcall(function()
        MySQL.insert.await([[
            INSERT INTO pvp_fitness (
                citizenid, run, drive, shoot, swim, day,
                run_m, drive_m, shoot_hits, swim_m, dive_s,
                run_paid, drive_paid, shoot_paid, swim_paid, dive_paid
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON DUPLICATE KEY UPDATE
                run = VALUES(run), drive = VALUES(drive), shoot = VALUES(shoot), swim = VALUES(swim),
                day = VALUES(day), run_m = VALUES(run_m), drive_m = VALUES(drive_m),
                shoot_hits = VALUES(shoot_hits), swim_m = VALUES(swim_m), dive_s = VALUES(dive_s),
                run_paid = VALUES(run_paid), drive_paid = VALUES(drive_paid),
                shoot_paid = VALUES(shoot_paid), swim_paid = VALUES(swim_paid), dive_paid = VALUES(dive_paid)
        ]], {
            citizenid, row.run, row.drive, row.shoot, row.swim, row.day,
            row.runMeters, row.driveMeters, row.shootHits, row.swimMeters, row.diveSeconds,
            row.runPaid and 1 or 0, row.drivePaid and 1 or 0, row.shootPaid and 1 or 0,
            row.swimPaid and 1 or 0, row.divePaid and 1 or 0,
        })
    end)
    if ok then
        dirty[citizenid] = nil
    else
        dirty[citizenid] = true
    end
    return ok
end

local function loadRow(citizenid)
    if rows[citizenid] then
        if dirty[citizenid] then saveRow(citizenid) end
        resetDay(rows[citizenid])
        return rows[citizenid]
    end

    local ok, dbRow = pcall(function()
        return MySQL.single.await('SELECT * FROM pvp_fitness WHERE citizenid = ?', { citizenid })
    end)
    if not ok then
        return nil
    end

    local row = blankRow()
    if dbRow then
        row.run = ClampConstitution(dbRow.run)
        row.drive = ClampConstitution(dbRow.drive)
        row.shoot = ClampConstitution(dbRow.shoot)
        row.swim = ClampConstitution(dbRow.swim)
        row.day = dbRow.day or row.day
        row.runMeters = tonumber(dbRow.run_m) or 0
        row.driveMeters = tonumber(dbRow.drive_m) or 0
        row.shootHits = tonumber(dbRow.shoot_hits) or 0
        row.swimMeters = tonumber(dbRow.swim_m) or 0
        row.diveSeconds = tonumber(dbRow.dive_s) or 0
        row.runPaid = tonumber(dbRow.run_paid) == 1
        row.drivePaid = tonumber(dbRow.drive_paid) == 1
        row.shootPaid = tonumber(dbRow.shoot_paid) == 1
        row.swimPaid = tonumber(dbRow.swim_paid) == 1
        row.divePaid = tonumber(dbRow.dive_paid) == 1
    end
    resetDay(row)
    rows[citizenid] = row
    return row
end

local function grantGoals(src, row)
    if not row.runPaid and row.runMeters >= Config.RunMeters then
        row.run = ClampConstitution(row.run + Config.GoalReward)
        row.runPaid = true
    end
    if not row.drivePaid and row.driveMeters >= Config.DriveMeters then
        row.drive = ClampConstitution(row.drive + Config.GoalReward)
        row.drivePaid = true
    end
    if not row.shootPaid and row.shootHits >= Config.ShootHits then
        row.shoot = ClampConstitution(row.shoot + Config.GoalReward)
        row.shootPaid = true
    end
    if not row.swimPaid and row.swimMeters >= Config.SwimMeters then
        row.swim = ClampConstitution(row.swim + Config.GoalReward)
        row.swimPaid = true
    end
    if not row.divePaid and row.diveSeconds >= Config.DiveSeconds then
        row.divePaid = true
        pendingLung[src] = true
    end
end

local function grantPendingLung(src)
    if not pendingLung[src] then return end
    pendingLung[src] = nil
    if exports['pvp-lung-capacity']:GetMaxSeconds(src) < 80 then
        exports['pvp-lung-capacity']:AddBonusSecond(src)
    end
end

local function stateFor(src, row)
    return {
        run = row.run,
        drive = row.drive,
        shoot = row.shoot,
        swim = row.swim,
        lung = exports['pvp-lung-capacity']:GetMaxSeconds(src),
        runMeters = row.runMeters,
        driveMeters = row.driveMeters,
        shootHits = row.shootHits,
        swimMeters = row.swimMeters,
        diveSeconds = row.diveSeconds,
    }
end

local function pushState(src)
    local citizenid = charId(src)
    if not citizenid then return end
    local row = loadRow(citizenid)
    if not row then return end
    TriggerClientEvent('pvp_fitness:client:setState', src, stateFor(src, row))
end

RegisterNetEvent('pvp_fitness:server:report', function(payload)
    local src = source
    if type(payload) ~= 'table' then return end

    local now = GetGameTimer()
    if lastReport[src] and (now - lastReport[src]) < ((Config.ReportSeconds * 1000) - 250) then
        return
    end

    local run = tonumber(payload.run) or 0
    local drive = tonumber(payload.drive) or 0
    local shoot = tonumber(payload.shoot) or 0
    local swim = tonumber(payload.swim) or 0
    local dive = tonumber(payload.dive) or 0
    if run < 0 or drive < 0 or swim < 0 or shoot < 0 or dive < 0 then return end
    if run > Config.MaxReportMeters or drive > Config.MaxReportMeters or swim > Config.MaxReportMeters then return end
    if shoot > Config.MaxReportHits or dive > Config.MaxReportDiveSeconds then return end

    local citizenid = charId(src)
    if not citizenid then return end

    local row = loadRow(citizenid)
    if not row then return end

    lastReport[src] = now
    row.runMeters = row.runMeters + math.floor(run)
    row.driveMeters = row.driveMeters + math.floor(drive)
    row.shootHits = row.shootHits + math.floor(shoot)
    row.swimMeters = row.swimMeters + math.floor(swim)
    row.diveSeconds = row.diveSeconds + math.floor(dive)
    grantGoals(src, row)
    if saveRow(citizenid) then
        grantPendingLung(src)
    end
    pushState(src)
end)

lib.callback.register('pvp_fitness:server:getState', function(source)
    local citizenid = charId(source)
    if not citizenid then return nil end
    local row = loadRow(citizenid)
    if not row then return nil end
    return stateFor(source, row)
end)

exports('GetRecoilMultiplier', function(src)
    local citizenid = charId(src)
    if not citizenid then return 1.0 end
    local row = loadRow(citizenid)
    if not row then return 1.0 end
    return 1.0 - (Config.RecoilReductionAtMax * FitnessScale(row.shoot))
end)

AddEventHandler('ND:characterLoaded', function(player)
    if player and player.source then pushState(player.source) end
end)

AddEventHandler('playerDropped', function()
    local src = source
    local citizenid = charId(src)
    if citizenid then
        saveRow(citizenid)
        rows[citizenid] = nil
        dirty[citizenid] = nil
    end
    playerCitizen[src] = nil
    lastReport[src] = nil
    pendingLung[src] = nil
end)
