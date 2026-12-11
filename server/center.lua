-- DisDev — ox_target proximity fork, MIT, https://discord.gg/DrSNm7w7tP

-- Colours set in the DisDev Admin Center (/disdev > Interactions, admin/module.json), when disdev_core is installed:
-- copied into the replicated convars, which every client follows at once. Without disdev_core: the setr of server.cfg.

local CONVARS = {
    Color = 'ox_target:color',
    Accent = 'ox_target:accent',
    TextColor = 'ox_target:textColor',
    BackgroundColor = 'ox_target:backgroundColor',
}

local function apply()
    if GetResourceState('disdev_core') ~= 'started' then return end

    for path, convar in pairs(CONVARS) do
        local ok, value = pcall(function() return exports.disdev_core:GetSetting(path) end)

        if ok and type(value) == 'string' and value:match('^#%x%x%x%x%x%x$') and GetConvar(convar, '') ~= value then
            SetConvarReplicated(convar, value)
        end
    end
end

AddEventHandler('disdev_core:settingsChanged', function(moduleId)
    if source ~= '' then return end -- never from a client
    if moduleId == 'target' then apply() end
end)

AddEventHandler('onResourceStart', function(resource)
    if resource == 'disdev_core' or resource == GetCurrentResourceName() then
        SetTimeout(3000, apply) -- the core reads its settings first
    end
end)
