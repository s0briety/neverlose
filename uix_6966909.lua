local _VERSION = "1.5"
local ui, files, json, common, color, base64 = ui, files, json, common, color, require("neverlose/base64")

local uix = {
    items = {}, -- Track all created items for the config system
    config = {
        file_path = "uix_configs.json",
        cache = {} -- Local cache of all configs in the file
    }
}
uix.__index = uix

-- Internal: Helper to serialize complex types for JSON
local function serialize_value(val)
    local vtype = type(val)
    if vtype == "userdata" or vtype == "table" then
        -- Handle color type
        if val.r and val.g and val.b and val.a then
            return { __type = "color", r = val.r, g = val.g, b = val.b, a = val.a }
        end
        -- Handle vector type
        if val.x and val.y and (val.z or true) then
            return { __type = "vector", x = val.x, y = val.y, z = val.z }
        end
    end
    return val
end

-- Internal: Helper to reconstruct complex types from JSON data
local function unserialize_value(val)
    if type(val) == "table" and val.__type then
        if val.__type == "color" then
            return color(val.r, val.g, val.b, val.a)
        elseif val.__type == "vector" then
            return vector(val.x, val.y, val.z)
        end
    end
    return val
end

-- Internal wrapper for MenuItem to handle the .value magic and auto-callbacks
local function wrap_item(item)
    if not item then return nil end
    
    local internal = {
        value = item:get(),
        user_callback = nil
    }

    local proxy = {
        raw = item
    }

    -- Automatically set the callback to sync the internal value
    item:set_callback(function()
        internal.value = item:get()
        if internal.user_callback then
            internal.user_callback(internal.value)
        end
    end)

    local wrapped = setmetatable(proxy, {
        __index = function(t, k)
            if k == "value" then
                return internal.value
            elseif k == "on_change" then
                return function(_, fn)
                    internal.user_callback = fn
                end
            elseif item[k] then
                return function(_, ...) 
                    return item[k](item, ...) 
                end
            end
            return nil
        end,
        __newindex = function(t, k, v)
            if k == "value" then
                item:set(v)
                internal.value = v -- Ensure local sync
            else
                rawset(t, k, v)
            end
        end
    })
    
    -- Store reference for the config system
    table.insert(uix.items, wrapped)
    
    return wrapped
end

-- Wrapper for MenuGroup to ensure created items are also wrapped
local function wrap_group(group)
    local methods = {
        "switch", "slider", "combo", "selectable", "color_picker", 
        "button", "hotkey", "input", "list", "listable", "label", "texture"
    }
    
    local wrapped_group = {}
    for _, method in ipairs(methods) do
        wrapped_group[method] = function(self, ...)
            local item = group[method](group, ...)
            return wrap_item(item)
        end
    end

    function wrapped_group:create(...)
        local raw_nested = group:create(...)
        return wrap_group(raw_nested)
    end

    return wrapped_group
end

-- ==========================================
-- Config System (Single File Database)
-- ==========================================

-- Internal: Load the entire file into the cache
local function refresh_cache()
    local content = files.read(uix.config.file_path)
    if content and content ~= "" then
        local status, decoded = pcall(json.parse, content)
        if status then
            uix.config.cache = decoded
            return true
        end
    end
    uix.config.cache = {}
    return false
end

-- Internal: Write the current cache back to the file
local function save_cache()
    local encoded = json.stringify(uix.config.cache)
    return files.write(uix.config.file_path, encoded)
end

function uix.config.set_path(path)
    uix.config.file_path = path .. "\\configs.json"
    refresh_cache()
end

function uix.config.get_all()
    refresh_cache()
    local names = {}
    for name, _ in pairs(uix.config.cache) do
        table.insert(names, name)
    end
    return names
end

function uix.config.get(name)
    refresh_cache()
    local b64_content = uix.config.cache[name]
    
    if not b64_content then return nil end
    
    local success, json_text = pcall(base64.decode, b64_content)
    if not success then return nil end
    
    return json.parse(json_text)
end

function uix.config.create(name)
    if uix.config.get(name) then
        return false, "Config already exists"
    end

    local data = {}
    local json_text = json.stringify(data)
    local b64_data = base64.encode(json_text)

    uix.config.cache[name] = b64_data
    return save_cache()
end

function uix.config.save(name)
    refresh_cache()
    
    local data = {}
    for i, item in ipairs(uix.items) do
        local itype = item:type()
        if itype ~= "button" and itype ~= "label" then
            data[tostring(i)] = serialize_value(item.value)
        end
    end

    local json_text = json.stringify(data)
    local b64_data = base64.encode(json_text)
    
    uix.config.cache[name] = b64_data
    return save_cache()
end

function uix.config.load(name)    
    local data = uix.config.get(name)
    if not data then return false end

    for i_str, val in pairs(data) do
        local i = tonumber(i_str)
        if i and uix.items[i] then
            local actual_val = unserialize_value(val)
            uix.items[i].value = actual_val
        end
    end
    
    return true
end

function uix.config.delete(name)
    refresh_cache()
    if uix.config.cache[name] then
        uix.config.cache[name] = nil
        return save_cache()
    end
    return false
end

-- ==========================================
-- Global UI state functions
-- ==========================================

uix.get_alpha = ui.get_alpha
uix.get_size = ui.get_size
uix.get_position = ui.get_position
uix.get_mouse = ui.get_mouse_position
uix.get_binds = ui.get_binds
uix.get_style = ui.get_style
uix.get_icon = ui.get_icon
uix.localize = ui.localize
uix.sidebar = ui.sidebar

function uix.create(name)
    local group = ui.create(name)
    return wrap_group(group)
end

function uix.find(...)
    local item = ui.find(...)
    return wrap_item(item)
end

return uix