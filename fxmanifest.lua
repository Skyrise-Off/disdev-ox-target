-- FX Information
fx_version 'cerulean'
use_experimental_fxv2_oal 'yes'
nui_callback_strict_mode 'true'
lua54 'yes'
game 'gta5'

-- Resource Information
name 'ox_target'
author 'Overextended'
version '1.18.1'
repository 'https://github.com/overextended/ox_target'
description ''
ox_target_proximity_version '1.1.0' -- DisDev proximity fork (version above stays upstream for lib.checkDependency)

-- Manifest
ui_page 'web/index.html'

shared_scripts {
    '@ox_lib/init.lua',
}

client_scripts {
    'client/main.lua',
}

server_scripts {
    'server/main.lua',
    'server/center.lua', -- proximity fork: colours of the DisDev Admin Center (optional)
}

disdev_admin 'admin/module.json' -- ignored without disdev_core

files {
    'web/**',
    'locales/*.json',
    'client/api.lua',
    'client/utils.lua',
    'client/state.lua',
    'client/debug.lua',
    'client/defaults.lua',
    'client/framework/nd.lua',
    'client/framework/ox.lua',
    'client/framework/esx.lua',
    'client/framework/qbx.lua',
    'client/compat/qtarget.lua',
    'client/proximity/main.lua',
    'client/proximity/settings.lua',
    'client/proximity/anchors.lua',
    'client/proximity/focus.lua',
    'client/proximity/scan.lua',
    'client/proximity/input.lua',
    'client/proximity/draw.lua',
    'client/proximity/dui.lua',
}

provide 'qtarget'

dependency 'ox_lib'
