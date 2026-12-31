local state = {
    run = Config.StartConstitution,
    drive = Config.StartConstitution,
    shoot = Config.StartConstitution,
    swim = Config.StartConstitution,
    lung = 15,
}

local pending = { run = 0.0, drive = 0.0, shoot = 0, swim = 0.0, dive = 0.0 }
local lastCoords = nil
local lastImpact = nil
local lastTick = GetGameTimer()
local tractionVehicle = nil
local baseTraction = nil

RegisterNetEvent('pvp_fitness:client:setState', function(row)
    if type(row) == 'table' then state = row end
end)

local function horizontalDistance(a, b)
    local dx = a.x - b.x
    local dy = a.y - b.y
    return math.sqrt((dx * dx) + (dy * dy))
end

local function restoreTraction()
    if tractionVehicle and baseTraction and DoesEntityExist(tractionVehicle) then
        SetVehicleHandlingFloat(tractionVehicle, 'CHandlingData', 'fTractionCurveMin', baseTraction)
    end
    tractionVehicle = nil
    baseTraction = nil
end

local function applyDrive(ped)
    if not IsPedInAnyVehicle(ped, false) then
        restoreTraction()
        return
    end

    local vehicle = GetVehiclePedIsIn(ped, false)
    if GetPedInVehicleSeat(vehicle, -1) ~= ped then
        restoreTraction()
        return
    end

    if tractionVehicle ~= vehicle then
        restoreTraction()
        tractionVehicle = vehicle
        baseTraction = GetVehicleHandlingFloat(vehicle, 'CHandlingData', 'fTractionCurveMin')
    end

    SetVehicleHandlingFloat(
        vehicle,
        'CHandlingData',
        'fTractionCurveMin',
        baseTraction + (0.20 * FitnessScale(state.drive))
    )
end

local function countHit(ped)
    local hit, coords = GetPedLastWeaponImpactCoord(ped)
    if not hit or not coords then return end
    if lastImpact and #(coords - lastImpact) < 0.05 then return end
    lastImpact = coords

    local handle, entity = FindFirstPed()
    local success = true
    while success do
        if entity ~= ped and DoesEntityExist(entity) and #(GetEntityCoords(entity) - coords) <= 2.0 then
            pending.shoot = pending.shoot + 1
            break
        end
        success, entity = FindNextPed(handle)
    end
    EndFindPed(handle)
end

local function take(field, maximum)
    local value = pending[field]
    local sent = math.min(value, maximum)
    pending[field] = value - sent
    return sent
end

CreateThread(function()
    Wait(1500)
    local row = lib.callback.await('pvp_fitness:server:getState', false)
    if row then state = row end
    lastCoords = GetEntityCoords(PlayerPedId())
    lastTick = GetGameTimer()

    while true do
        local ped = PlayerPedId()
        local now = GetGameTimer()
        local dt = math.max(0.0, (now - lastTick) / 1000.0)
        lastTick = now
        local coords = GetEntityCoords(ped)
        local moved = lastCoords and horizontalDistance(coords, lastCoords) or 0.0
        lastCoords = coords

        if not IsEntityDead(ped) then
            if (IsPedSprinting(ped) or IsPedRunning(ped)) and not IsPedInAnyVehicle(ped, false) then
                pending.run = pending.run + moved
            end

            if IsPedInAnyVehicle(ped, false) and GetPedInVehicleSeat(GetVehiclePedIsIn(ped, false), -1) == ped then
                pending.drive = pending.drive + moved
            end

            if IsPedSwimmingUnderWater(ped) then
                pending.dive = pending.dive + dt
            elseif IsPedSwimming(ped) then
                pending.swim = pending.swim + moved
            end

            if IsPedShooting(ped) then
                countHit(ped)
            end

            if IsPedSprinting(ped) then
                RestorePlayerStamina(PlayerId(), 0.20 * FitnessScale(state.run))
            end
        end

        Wait(0)
    end
end)

CreateThread(function()
    while true do
        local ped = PlayerPedId()
        SetSwimMultiplierForPlayer(PlayerId(), 1.0 + (0.15 * FitnessScale(state.swim)))
        applyDrive(ped)

        if pending.run > 0 or pending.drive > 0 or pending.shoot > 0 or pending.swim > 0 or pending.dive > 0 then
            TriggerServerEvent('pvp_fitness:server:report', {
                run = take('run', Config.MaxReportMeters),
                drive = take('drive', Config.MaxReportMeters),
                shoot = take('shoot', Config.MaxReportHits),
                swim = take('swim', Config.MaxReportMeters),
                dive = take('dive', Config.MaxReportDiveSeconds),
            })
        end

        Wait((Config.ReportSeconds or 2) * 1000)
    end
end)

exports('GetRecoilMultiplier', function()
    return 1.0 - (Config.RecoilReductionAtMax * FitnessScale(state.shoot))
end)

AddEventHandler('onResourceStop', function(resource)
    if resource ~= GetCurrentResourceName() then return end
    restoreTraction()
    SetSwimMultiplierForPlayer(PlayerId(), 1.0)
end)
