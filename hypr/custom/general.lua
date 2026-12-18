-- Your own changes. Loaded after the defaults in hyprland/general.lua; never overwritten.

-- Orientation-aware 3rd-window placement on visible dwindle workspaces:
--   Landscape monitor (eff_w >= eff_h): 2 windows stacked top-to-bottom [A / B]
--     -> place 3rd window in the right half (50% width, full height), keeping [A / B] on the left.
--   Portrait monitor (eff_h > eff_w, accounting for monitor.transform): 2 windows side-by-side [A | B]
--     -> place 3rd window in the bottom half (full width, 50% height), keeping [A | B] on top.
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

    local function is_portrait_monitor(mon)
        if not mon or not mon.width or not mon.height then return false end
        local w, h = mon.width, mon.height
        if mon.transform and (mon.transform % 2 == 1) then
            w, h = h, w
        end
        return h > w
    end

    local function is_stacked_vertically(ba, bb)
        local no_y_overlap = (ba.y + ba.h <= bb.y + TOL) or (bb.y + bb.h <= ba.y + TOL)
        local x_overlap = math.min(ba.x + ba.w, bb.x + bb.w) > math.max(ba.x, bb.x) + TOL
        return no_y_overlap and x_overlap
    end

    local function is_side_by_side(ba, bb)
        local no_x_overlap = (ba.x + ba.w <= bb.x + TOL) or (bb.x + bb.w <= ba.x + TOL)
        local y_overlap = math.min(ba.y + ba.h, bb.y + bb.h) > math.max(ba.y, bb.y) + TOL
        return no_x_overlap and y_overlap
    end

    local function is_pair_aligned(ba, bb, portrait)
        if portrait then
            return is_side_by_side(ba, bb)
        end
        return is_stacked_vertically(ba, bb)
    end

    local function is_already_full_half(ba, bb, bc, portrait)
        if portrait then
            local top_edge = math.min(ba.y, bb.y)
            local bottom_edge = math.max(ba.y + ba.h, bb.y + bb.h)
            local total_w = math.max(ba.x + ba.w, bb.x + bb.w, bc.x + bc.w)
                          - math.min(ba.x, bb.x, bc.x)
            local on_bottom = bc.y >= bottom_edge - TOL
            local on_top = bc.y + bc.h <= top_edge + TOL
            return (on_bottom or on_top) and bc.w >= total_w * 0.75
        end
        local left_edge = math.min(ba.x, bb.x)
        local right_edge = math.max(ba.x + ba.w, bb.x + bb.w)
        local total_h = math.max(ba.y + ba.h, bb.y + bb.h, bc.y + bc.h)
                      - math.min(ba.y, bb.y, bc.y)
        local on_right = bc.x >= right_edge - TOL
        local on_left = bc.x + bc.w <= left_edge + TOL
        return (on_right or on_left) and bc.h >= total_h * 0.75
    end

    local function focus_addr(addr)
        hl.dispatch(hl.dsp.focus({ window = "address:" .. addr }))
    end

    local function rearrange(win_addr, ws_id)
        if busy or _G.__deckards_suppress_rearrange then return end

        local target = hl.get_window("address:" .. win_addr)
        if not target or target.floating or target.pinned or not target.mapped or target.hidden then
            return
        end

        local ws = target.workspace
        if not ws or ws.special or not ws.id or ws.id < 0 then return end
        if ws_id and ws.id ~= ws_id then return end
        if ws.tiled_layout ~= "dwindle" then return end

        -- Trigger on any visible workspace across monitors; skip hidden/background workspaces.
        local is_visible = ws.visible
        if is_visible == nil then
            local active_ws = hl.get_active_workspace()
            is_visible = active_ws ~= nil and active_ws.id == ws.id
        end
        if not is_visible then return end

        local portrait = is_portrait_monitor(ws.monitor or target.monitor)

        -- Collect tiled (non-floating, non-pinned, mapped) windows on this workspace.
        local others = {}
        for _, w in ipairs(hl.get_workspace_windows(ws) or {}) do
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

        if not is_pair_aligned(ba, bb, portrait) or is_already_full_half(ba, bb, bc, portrait) then
            return
        end

        -- Remember prior focus so silent moves onto another monitor's visible workspace don't steal focus.
        local prev_win = hl.get_active_window()
        local prev_addr = prev_win and prev_win.address or nil
        local same_ws = prev_win and prev_win.workspace and prev_win.workspace.id == ws.id

        busy = true
        pcall(function()
            -- 1. Promote C to a direct child of the workspace root.
            focus_addr(addr_c)
            hl.dispatch(hl.dsp.layout("movetoroot"))

            -- 2. Flip root split if C does not span the full cross-axis (height on landscape, width on portrait).
            local wa = hl.get_window("address:" .. addr_a)
            local wb = hl.get_window("address:" .. addr_b)
            local wc = hl.get_window("address:" .. addr_c)
            ba, bb, bc = get_box(wa), get_box(wb), get_box(wc)
            if ba and bb and bc then
                if portrait then
                    local total_w = math.max(ba.x + ba.w, bb.x + bb.w, bc.x + bc.w)
                                  - math.min(ba.x, bb.x, bc.x)
                    if bc.w < total_w * 0.75 then
                        focus_addr(addr_c)
                        hl.dispatch(hl.dsp.layout("togglesplit"))
                    end
                else
                    local total_h = math.max(ba.y + ba.h, bb.y + bb.h, bc.y + bc.h)
                                  - math.min(ba.y, bb.y, bc.y)
                    if bc.h < total_h * 0.75 then
                        focus_addr(addr_c)
                        hl.dispatch(hl.dsp.layout("togglesplit"))
                    end
                end
            end

            -- 3. Ensure C sits on the far half (right on landscape, bottom on portrait).
            wa = hl.get_window("address:" .. addr_a)
            wc = hl.get_window("address:" .. addr_c)
            ba, bc = get_box(wa), get_box(wc)
            if ba and bc then
                local on_wrong_side = portrait and (bc.y < ba.y) or (not portrait and (bc.x < ba.x))
                if on_wrong_side then
                    focus_addr(addr_c)
                    hl.dispatch(hl.dsp.layout("swapsplit"))
                end
            end

            -- 4. Ensure A and B keep their original pair orientation (stacked on landscape, side-by-side on portrait).
            wa = hl.get_window("address:" .. addr_a)
            wb = hl.get_window("address:" .. addr_b)
            ba, bb = get_box(wa), get_box(wb)
            if ba and bb and not is_pair_aligned(ba, bb, portrait) then
                focus_addr(addr_a)
                hl.dispatch(hl.dsp.layout("togglesplit"))
            end

            -- 5. Keep focus on C on the active workspace, or restore prior focus if rearranged on another monitor.
            if same_ws or not prev_addr then
                focus_addr(addr_c)
            else
                focus_addr(prev_addr)
            end
        end)
        busy = false
    end

    local function schedule_rearrange(win, ws)
        if busy or _G.__deckards_suppress_rearrange then return end
        if not win or not win.address or win.floating or win.pinned then return end
        local target_ws = ws or win.workspace
        if not target_ws or target_ws.special or not target_ws.id or target_ws.id < 0 then
            return
        end
        if target_ws.tiled_layout ~= "dwindle" then return end

        -- Only schedule when arriving onto an existing 2-window aligned pair so windows #1 and #2
        -- of a multi-window layout restore do not queue stale timers that misfire once #3 arrives.
        local portrait = is_portrait_monitor(target_ws.monitor or win.monitor)
        local others = {}
        for _, w in ipairs(hl.get_workspace_windows(target_ws) or {}) do
            if w.mapped and not w.hidden and not w.floating and not w.pinned then
                if w.address ~= win.address then
                    table.insert(others, w)
                end
            end
        end
        if #others ~= 2 then return end
        local ba, bb = get_box(others[1]), get_box(others[2])
        if not (ba and bb) or not is_pair_aligned(ba, bb, portrait) then return end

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
