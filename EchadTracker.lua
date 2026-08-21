_addon.name = 'EchadTracker'
_addon.author = 'Amritadyne'
_addon.version = '1.2.1'
_addon.commands = {'echad', 'et'}

require('luau')
local texts = require('texts')
local config = require('config')
local packets = require('packets')

local DEDICATION_BUFF_ID = 249
local ECHAD_RING_ITEM_ID = 27556

local COOLDOWN_DURATION = 7200
local PENDING_WINDOW = 8
local NORMAL_EXP_POOL = 30000
local PLUS_EXP_POOL = 60000
local SAVE_INTERVAL = 60

local NORMAL_DEDICATION_PORTION = 0.60
local PLUS_DEDICATION_PORTION = 0.75

local RAINBOW_INTERVAL = 2 / 3

local defaults = {
    display = {
        pos = {
            x = 300,
            y = 100
        },
        text = {
            font = 'Arial',
            size = 11,
            stroke = {
                width = 1.5,
                alpha = 200,
                red = 0,
                green = 0,
                blue = 0
            },
        },
        bg = {
            alpha = 160,
            red = 15,
            green = 15,
            blue = 20,
            visible = true
        },
        padding = 5,
        flags = {
            draggable = false
        }
    },
    cooldown_end = 0,
    exp_remaining = 0,
    plus = false,
    rainbow = true
}

local settings = config.load(defaults)

local box = texts.new(settings.display, settings)
box:text('Echad: Initializing...')
box:show()

local plus_letters = {}
local last_rainbow_time = 0
local rainbow_offset = 0

local rainbow_colors = {
    {255, 70, 70},
    {255, 190, 60},
    {255, 255, 80},
    {80, 255, 100},
    {80, 220, 255},
    {100, 120, 255},
    {210, 100, 255}
}

local plus_positions = {
    {2, 1},
    {12, 3},
    {22, 5},
    {32, 7}
}

for i, letter in ipairs({'P', 'L', 'U', 'S'}) do
    local badge = texts.new(
        {
            pos = {
                x = 0,
                y = 0
            },
            text = {
                font = 'Arial',
                size = 11,
                alpha = 255,
                red = 255,
                green = 255,
                blue = 255,
                stroke = {
                    width = 1.5,
                    alpha = 255,
                    red = 0,
                    green = 0,
                    blue = 0
                }
            },
            bg = {
                visible = false
            },
            padding = 0,
            flags = {
                draggable = false
            }
        }
    )

    badge:text(letter)
    badge:show()

    plus_letters[i] = badge
end

local ring_pending = false
local pending_timestamp = 0
local last_tick = 0

local dragging = false
local drag_offset_x = 0
local drag_offset_y = 0

local settings_dirty = false
local last_save = os.time()

local function get_max_pool()
    if settings.plus then
        return PLUS_EXP_POOL
    end

    return NORMAL_EXP_POOL
end

local function get_dedication_portion()
    if settings.plus then
        return PLUS_DEDICATION_PORTION
    end

    return NORMAL_DEDICATION_PORTION
end

local function mark_dirty()
    settings_dirty = true
end

local function save_settings(force)
    if not settings_dirty then
        return
    end

    local now = os.time()

    if not force and (now - last_save < SAVE_INTERVAL) then
        return
    end

    settings:save()

    last_save = now
    settings_dirty = false
end

local function format_time(seconds)
    seconds = math.max(0, math.floor(seconds))

    local hrs = math.floor(seconds / 3600)
    local mins = math.floor((seconds % 3600) / 60)
    local secs = seconds % 60

    if hrs > 0 then
        return string.format(
            '%d:%02d:%02d',
            hrs,
            mins,
            secs
        )
    end

    return string.format(
        '%02d:%02d',
        mins,
        secs
    )
end

local function format_num(amount)
    local formatted = tostring(amount)
    local k

    while true do
        formatted, k = string.gsub(
            formatted,
            "^(-?%d+)(%d%d%d)",
            '%1,%2'
        )

        if k == 0 then
            break
        end
    end

    return formatted
end

local function show_help()
    windower.add_to_chat(
        207,
        '[EchadTracker] Commands:'
    )

    windower.add_to_chat(
        207,
        '//et help - Show this help'
    )

    windower.add_to_chat(
        207,
        '//et reset - Reset cooldown and EXP/LP pool'
    )

    windower.add_to_chat(
        207,
        '//et set <minutes> - Set cooldown from now'
    )

    windower.add_to_chat(
        207,
        '//et pool <amount> - Set remaining EXP/LP pool'
    )

    windower.add_to_chat(
        207,
        '//et plus - Toggle Chain Experience Bonus PLUS mode'
    )

    windower.add_to_chat(
        207,
        '//et rainbow - Toggle PLUS rainbow effect'
    )

    windower.add_to_chat(
        207,
        '//et hide - Hide the display'
    )

    windower.add_to_chat(
        207,
        '//et show - Show the display'
    )
end

local function update_plus_badge()

    if not settings.plus then
        for _, badge in ipairs(plus_letters) do
            badge:hide()
        end

        return
    end

    local x, y = box:pos()
    local width, height = box:extents()

    local base_x = x + width - 34
    local base_y = y + 2

    for i, badge in ipairs(plus_letters) do
        local offset_x = plus_positions[i][1]
        local offset_y = plus_positions[i][2]

        badge:pos(
            base_x + offset_x,
            base_y + offset_y
        )

        badge:show()
    end

    if not settings.rainbow then
        for _, badge in ipairs(plus_letters) do
            badge:color(255, 255, 255)
        end

        return
    end

    local now = os.clock()

    if now - last_rainbow_time >= RAINBOW_INTERVAL then
        last_rainbow_time = now

        rainbow_offset =
            (rainbow_offset + 1) % #rainbow_colors

        for i, badge in ipairs(plus_letters) do
            local color_index =
                ((rainbow_offset + i - 2) % #rainbow_colors) + 1

            local color =
                rainbow_colors[color_index]

            badge:color(
                color[1],
                color[2],
                color[3]
            )
        end
    end
end

windower.register_event('mouse', function(
    type,
    x,
    y,
    delta,
    blocked
)

    if blocked then
        return
    end

    if type == 1 then
        if not box:hover(x, y) then
            return
        end

        dragging = true

        drag_offset_x =
            x - settings.display.pos.x

        drag_offset_y =
            y - settings.display.pos.y

        return true
    end

    if type == 2 then
        if not dragging then
            return
        end

        dragging = false

        mark_dirty()
        save_settings(true)

        return true
    end

    if type == 0 and dragging then
        local new_x =
            x - drag_offset_x

        local new_y =
            y - drag_offset_y

        box:pos(
            new_x,
            new_y
        )

        settings.display.pos.x =
            new_x

        settings.display.pos.y =
            new_y

        return true
    end
end)

windower.register_event('outgoing chunk', function(
    id,
    original,
    modified,
    injected,
    blocked
)

    if blocked or injected then
        return
    end

    if id ~= 0x037 then
        return
    end

    local packet = packets.parse(
        'outgoing',
        original
    )

    if not packet then
        return
    end

    if not packet['Bag'] or not packet['Slot'] then
        return
    end

    local item = windower.ffxi.get_items(
        packet['Bag'],
        packet['Slot']
    )

    if not item or not item.id then
        return
    end

    if item.id ~= ECHAD_RING_ITEM_ID then
        return
    end

    ring_pending = true
    pending_timestamp = os.time()
end)

windower.register_event('incoming chunk', function(
    id,
    original,
    modified,
    injected,
    blocked
)

    if blocked or injected then
        return
    end

    if id ~= 0x02D then
        return
    end

    if settings.exp_remaining <= 0 then
        return
    end

    local packet = packets.parse(
        'incoming',
        original
    )

    if not packet then
        return
    end

    local message_id =
        tonumber(packet['Message'])

    local total_gain =
        tonumber(packet['Param 1']) or 0

    local target_id =
        tonumber(packet['Target']) or 0

    if not message_id or total_gain <= 0 then
        return
    end

    local is_exp = (
        message_id == 8 or
        message_id == 105 or
        message_id == 253
    )

    local is_lp = (
        message_id == 371 or
        message_id == 372
    )

    if not is_exp and not is_lp then
        return
    end

    if target_id == 0 then
        return
    end

    local target =
        windower.ffxi.get_mob_by_id(target_id)

    if not target then
        return
    end

    if target.spawn_type ~= 16 then
        return
    end

    local dedication_bonus = math.floor(
        total_gain * get_dedication_portion() + 0.5
    )

    if dedication_bonus <= 0 then
        return
    end

    local old_pool =
        settings.exp_remaining

    settings.exp_remaining = math.max(
        0,
        settings.exp_remaining - dedication_bonus
    )

    if settings.exp_remaining ~= old_pool then
        mark_dirty()

        if settings.exp_remaining == 0 then
            save_settings(true)

            windower.add_to_chat(
                207,
                '[EchadTracker] Dedication EXP/LP pool exhausted.'
            )
        end
    end
end)

windower.register_event('gain buff', function(buff_id)

    if buff_id ~= DEDICATION_BUFF_ID then
        return
    end

    local now = os.time()

    if not ring_pending then
        return
    end

    if now - pending_timestamp > PENDING_WINDOW then
        ring_pending = false
        return
    end

    settings.cooldown_end =
        now + COOLDOWN_DURATION

    settings.exp_remaining =
        get_max_pool()

    mark_dirty()
    save_settings(true)

    ring_pending = false

    windower.add_to_chat(
        207,
        string.format(
            '[EchadTracker] Echad Ring activated! ' ..
            'Ready at %s. Pool: %s EXP/LP.',
            os.date(
                '%H:%M:%S',
                settings.cooldown_end
            ),
            format_num(get_max_pool())
        )
    )
end)

windower.register_event('lose buff', function(buff_id)

    if buff_id ~= DEDICATION_BUFF_ID then
        return
    end

    if settings.exp_remaining <= 0 then
        return
    end

    settings.exp_remaining = 0

    mark_dirty()
    save_settings(true)
end)

windower.register_event('prerender', function()

    local now = os.time()

    if now == last_tick then
        update_plus_badge()
        return
    end

    last_tick = now

    if ring_pending and
       (now - pending_timestamp > PENDING_WINDOW) then
        ring_pending = false
    end

    save_settings(false)

    local cd_text

    if settings.cooldown_end > now then
        local remaining =
            settings.cooldown_end - now

        cd_text = string.format(
            '\\cs(255,100,100)%s\\cr',
            format_time(remaining)
        )
    else
        cd_text =
            '\\cs(100,255,100)READY\\cr'
    end

    local pool_text

    if settings.exp_remaining > 0 then

        local pool_color

        if settings.exp_remaining >= 20000 then
            pool_color = '100,255,100'
        elseif settings.exp_remaining >= 10000 then
            pool_color = '255,255,100'
        else
            pool_color = '255,100,100'
        end

        pool_text = string.format(
            '\\cs(%s)%s\\cr / %s',
            pool_color,
            format_num(settings.exp_remaining),
            format_num(get_max_pool())
        )

    else
        pool_text = string.format(
            '\\cs(140,140,140)0 / %s\\cr',
            format_num(get_max_pool())
        )
    end

    box:text(
        string.format(
            'Echad:  %s\nEXP/LP: %s',
            cd_text,
            pool_text
        )
    )

    update_plus_badge()
end)

windower.register_event('logout', function()
    save_settings(true)
end)

windower.register_event('unload', function()

    save_settings(true)

    for _, badge in ipairs(plus_letters) do
        badge:destroy()
    end

    box:destroy()
end)

windower.register_event('addon command', function(cmd, ...)

    local args = {...}

    cmd = cmd and cmd:lower() or ''

    if cmd == '' or cmd == 'help' then
        show_help()
        return
    end

    if cmd == 'reset' then

        settings.cooldown_end = 0
        settings.exp_remaining = 0
        ring_pending = false

        mark_dirty()
        save_settings(true)

        windower.add_to_chat(
            207,
            '[EchadTracker] Cooldown and pool reset.'
        )

        return
    end

    if cmd == 'plus' then

        if settings.exp_remaining > 0 then
            windower.add_to_chat(
                207,
                '[EchadTracker] Finish the current Dedication ' ..
                'pool before changing PLUS mode.'
            )

            return
        end

        settings.plus = not settings.plus

        mark_dirty()
        save_settings(true)

        windower.add_to_chat(
            207,
            string.format(
                '[EchadTracker] Chain Experience Bonus PLUS: %s.',
                settings.plus and 'ON' or 'OFF'
            )
        )

        return
    end

    if cmd == 'rainbow' then

        settings.rainbow = not settings.rainbow

        mark_dirty()
        save_settings(true)

        if not settings.rainbow then
            for _, badge in ipairs(plus_letters) do
                badge:color(255, 255, 255)
            end
        end

        windower.add_to_chat(
            207,
            string.format(
                '[EchadTracker] PLUS rainbow effect: %s.',
                settings.rainbow and 'ON' or 'OFF'
            )
        )

        return
    end

    if cmd == 'pool' then

        if not args[1] then
            windower.add_to_chat(
                207,
                '[EchadTracker] Usage: //et pool <0-' ..
                format_num(get_max_pool()) .. '>'
            )
            return
        end

        local val = tonumber(args[1])

        if not val then
            windower.add_to_chat(
                207,
                '[EchadTracker] Pool must be a number.'
            )
            return
        end

        val = math.floor(val)

        val = math.min(
            get_max_pool(),
            math.max(0, val)
        )

        settings.exp_remaining = val

        mark_dirty()
        save_settings(true)

        windower.add_to_chat(
            207,
            string.format(
                '[EchadTracker] Pool set to %s.',
                format_num(settings.exp_remaining)
            )
        )

        return
    end

    if cmd == 'set' then

        if not args[1] then
            windower.add_to_chat(
                207,
                '[EchadTracker] Usage: //et set <minutes>'
            )
            return
        end

        local mins = tonumber(args[1])

        if not mins then
            windower.add_to_chat(
                207,
                '[EchadTracker] Minutes must be a number.'
            )
            return
        end

        mins = math.floor(mins)

        if mins < 0 then
            mins = 0
        end

        settings.cooldown_end =
            os.time() + (mins * 60)

        mark_dirty()
        save_settings(true)

        windower.add_to_chat(
            207,
            string.format(
                '[EchadTracker] Cooldown set to %d minutes.',
                mins
            )
        )

        return
    end

    if cmd == 'hide' then
        box:hide()

        for _, badge in ipairs(plus_letters) do
            badge:hide()
        end

        return
    end

    if cmd == 'show' then
        box:show()
        update_plus_badge()
        return
    end

    windower.add_to_chat(
        207,
        '[EchadTracker] Unknown command. Use //et help.'
    )
end)