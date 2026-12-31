function FitnessScale(value)
    value = tonumber(value) or Config.StartConstitution
    if value < Config.StartConstitution then value = Config.StartConstitution end
    if value > Config.MaxConstitution then value = Config.MaxConstitution end
    return (value - Config.StartConstitution) / (Config.MaxConstitution - Config.StartConstitution)
end

function ClampConstitution(value)
    value = math.floor(tonumber(value) or Config.StartConstitution)
    if value < Config.StartConstitution then return Config.StartConstitution end
    if value > Config.MaxConstitution then return Config.MaxConstitution end
    return value
end
