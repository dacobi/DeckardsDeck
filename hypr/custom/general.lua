-- Your own changes. Loaded after the defaults in hyprland/general.lua; never overwritten.

-- Place a 3rd tiled window in the right half whenever the active dwindle
-- workspace has 2 tiled windows stacked top-to-bottom.
do
    local TOL = 8
    local busy = false

    local function get_box(win)
        if not win then return nil end
        local at, sz = win.at, win.size
        if type(at) ~= "table" or type(sz) ~= "table" then return nil end
        local x = at[1] or at.x
        local y = at[2] or at.y
        local w = sz[1] or sz.w or sz.x
        local h = sz[2] or sz.h or sz.y
        if not (x and y and w and h) or w <= 0 or h <= 0 then return nil end
        return { x = x, y = y, w = w, h = h }
    end

    local function is_stacked_vertically(ba, bb)
        local no_y_overlap = (ba.y + ba.h <= bb.y + TOL) or (bb.y + bb.h <= ba.y + TOL)
        local x_overlap = math.min(ba.x + ba.w, bb.x + bb.w) > math.max(ba.x, bb.x) + TOL
        return no_y_overlap and x_overlap
    end

    local function is_right_half(ba, bb, bc)
        local left_right_edge = math.max(ba.x + ba.w, bb.x + bb.w)
        local min_y = math.min(ba.y, bb.y, bc.y)
        local max_y = math.max(ba.y + ba.h, bb.y + bb.h, bc.y + bc.h)
        return bc.x >= left_right_edge - TOL and bc.h >= (max_y - min_y) * 0.75
    end

    local function focus_addr(addr)
        hl.dispatch(hl.dsp.focus({ window = "address:" .. addr }))
    end

    local function rearrange(win_addr, ws_id)
        if busy then return end

        local active_ws = hl.get_active_workspace()
        if not active_ws or active_ws.special or not active_ws.id or active_ws.id < 0 then
            return
        end
        if ws_id and active_ws.id ~= ws_id then return end
        if active_ws.tiled_layout ~= "dwindle" then return end

        local target = hl.get_window("address:" .. win_addr)
        if not target or target.floating or target.pinned or not target.mapped or target.hidden then
            return
        end
        if not target.workspace or target.workspace.id ~= active_ws.id then
            return
        end

        -- Collect tiled (non-floating, non-pinned, mapped) windows on this workspace.
        local others = {}
        for _, w in ipairs(hl.get_workspace_windows(active_ws) or {}) do
            if w.mapped and not w.hidden and not w.floating and not w.pinned then
                if w.address ~= target.address then
                    table.insert(others, w)
                end
            end
        end
        if #others ~= 2 then return end

        local addr_a, addr_b, addr_c = others[1].address, others[2].address, target.address
        local ba, bb, bc = get_box(others[1]), get_box(others[2]), get_box(target)
        if not (ba and bb and bc) then return end

        -- Only fire if the other two windows are stacked top-to-bottom and C isn't already on the right half.
        if not is_stacked_vertically(ba, bb) or is_right_half(ba, bb, bc) then
            return
        end

        busy = true
        pcall(function()
            -- 1. Promote C to a direct child of the workspace root.
            focus_addr(addr_c)
            hl.dispatch(hl.dsp.layout("movetoroot"))

            -- 2. Flip root split to left/right if C does not span full height yet.
            local wa = hl.get_window("address:" .. addr_a)
            local wb = hl.get_window("address:" .. addr_b)
            local wc = hl.get_window("address:" .. addr_c)
            ba, bb, bc = get_box(wa), get_box(wb), get_box(wc)
            if ba and bb and bc then
                local total_h = math.max(ba.y + ba.h, bb.y + bb.h, bc.y + bc.h)
                              - math.min(ba.y, bb.y, bc.y)
                if bc.h < total_h * 0.75 then
                    focus_addr(addr_c)
                    hl.dispatch(hl.dsp.layout("togglesplit"))
                end
            end

            -- 3. Ensure C sits on the right half.
            wa = hl.get_window("address:" .. addr_a)
            wc = hl.get_window("address:" .. addr_c)
            ba, bc = get_box(wa), get_box(wc)
            if ba and bc and bc.x < ba.x then
                focus_addr(addr_c)
                hl.dispatch(hl.dsp.layout("swapsplit"))
            end

            -- 4. Ensure A and B remain stacked top-to-bottom on the left half.
            wa = hl.get_window("address:" .. addr_a)
            wb = hl.get_window("address:" .. addr_b)
            ba, bb = get_box(wa), get_box(wb)
            if ba and bb and not is_stacked_vertically(ba, bb) then
                focus_addr(addr_a)
                hl.dispatch(hl.dsp.layout("togglesplit"))
            end

            -- 5. Keep focus on the newly placed 3rd window.
            focus_addr(addr_c)
        end)
        busy = false
    end

    local function schedule_rearrange(win, ws)
        if not win or not win.address or win.floating or win.pinned then return end
        local target_ws = ws or win.workspace
        if not target_ws or target_ws.special or not target_ws.id or target_ws.id < 0 then
            return
        end
        local addr, ws_id = win.address, target_ws.id
        -- Always defer briefly so follow=true workspace moves and float/tile window rules settle first.
        hl.timer(function()
            rearrange(addr, ws_id)
        end, { timeout = 30, type = "oneshot" })
    end

    hl.on("window.open", function(win)
        schedule_rearrange(win, win and win.workspace or nil)
    end)

    hl.on("window.move_to_workspace", function(win, ws)
        schedule_rearrange(win, ws)
    end)
end
