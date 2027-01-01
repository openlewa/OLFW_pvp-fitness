fx_version 'cerulean'
game 'gta5'

name 'pvp-fitness'
author 'openlewa'
description 'Daily fitness goals and constitution'
version '1.0.0'
lua54 'yes'

shared_scripts {
    '@ox_lib/init.lua',
    'config.lua',
    'shared/rules.lua'
}

client_script 'client.lua'
server_scripts {
    '@oxmysql/lib/MySQL.lua',
    'server.lua'
}

dependencies {
    'ox_lib',
    'oxmysql',
    'nd-pvp-bridge',
    'pvp-lung-capacity',
}
