classdef EMTagApp < matlab.apps.AppBase

    % UI Components
    properties (Access = private)
        UIFigure                matlab.ui.Figure
        UIAxes                  matlab.ui.control.UIAxes
        UIAxes2                 matlab.ui.control.UIAxes
        GridMain                matlab.ui.container.GridLayout
        TypeListBox             matlab.ui.control.ListBox
        ModeLabel               matlab.ui.control.Label
        CrosshairLine           matlab.graphics.chart.decoration.ConstantLine
        MicrometerLine          matlab.graphics.chart.decoration.ConstantLine
        Menu                    matlab.ui.container.Menu
        Slider                  matlab.ui.control.Slider
        ShortcutsLabel          matlab.ui.control.Label
        ButtonGrid              matlab.ui.container.GridLayout
        DoneButton              matlab.ui.control.Button
        QuitButton              matlab.ui.control.Button
        CancelButton            matlab.ui.control.Button
    end

    % Plot Handles
    properties (Access = private)
        xPlotHandle
        yPlotHandle
        xPlotHandle2
        yPlotHandle2
    end

    % Data Properties
    properties (Access = private)
        xData                   (1,:) double
        yData                   (1,:) double
        regionTags              table
    end

    % Region Selection and Configuration
    properties (Access = private)
        hasFirstPointSelected   logical = false
        temporarySelection      (1,:) struct = struct("start", nan, "end", nan, "type", "")
        currentSelectedRegion   matlab.graphics.chart.decoration.ConstantRegion
        selectedRegions         matlab.graphics.chart.decoration.ConstantRegion
        validSelectionBounds    (1,2) double {mustBeInteger, mustBePositive} = [1 1]
        isTagged                (1,:) logical = false(1,1);
        eyeMovementTypes        string = ["saccade", "drift", "blink"]
        regionColors            (:,3) double = []
        alphaUnselected         double = 0.25
        alphaSelected           double = 0.4
    end

    % Session State
    properties (Access = private)
        appAction               string = "cancel"
    end

    % Interaction Modes
    properties (Access = private)
        zoomEnabled             logical = false
        panEnabled              logical = false
        isShiftDown             logical = false
        editEnabled             logical = false
        suppressTypeApply       logical = false
        cutEnabled              logical = false
    end

    methods (Access = private)

        % ========== Input Handling and Callbacks ==========

        function handleMousePress(app, src, event)
            mouseX = event.IntersectionPoint(1);
            [~, clickedIndex] = min(abs(app.xPlotHandle.XData - mouseX));

            if app.cutEnabled
                app.performCut(clickedIndex);
                return;
            end

            if app.editEnabled
                return;
            end

            if ~app.hasFirstPointSelected
                if app.isTagged(clickedIndex)
                    available = find(~app.isTagged);
                    [~, closest] = min(abs(available - clickedIndex));
                    clickedIndex = available(closest);
                end
                app.temporarySelection.type = app.TypeListBox.ValueIndex;
                app.temporarySelection.start = clickedIndex;
                app.CrosshairLine.Value = app.xPlotHandle.XData(clickedIndex);
                % app.CrosshairLine.Visible = "off";
                app.currentSelectedRegion = app.plotRegion([clickedIndex, clickedIndex+1], app.TypeListBox.ValueIndex);
                app.currentSelectedRegion.HitTest = "off";
                app.hasFirstPointSelected = true;
                app.validSelectionBounds = app.findValidBounds();
            else
                if numunique(app.currentSelectedRegion.Value) == 1
                    warning("Must choose different x-location");
                    beep;
                    return;
                end

                % Clamp the endpoint to the free gap around the anchor, then
                % reject if the resulting span still touches any existing tag.
                % Guards against a stale endpoint from a missed motion event.
                endpoint = clip(app.currentSelectedRegion.Value(2), ...
                    app.validSelectionBounds(1), app.validSelectionBounds(2));
                app.currentSelectedRegion.Value(2) = endpoint;
                app.currentSelectedRegion.Value = sort(app.currentSelectedRegion.Value, "ascend");
                span = app.currentSelectedRegion.Value(1):app.currentSelectedRegion.Value(2);
                if any(app.isTagged(span))
                    warning("Selection overlaps an existing tag");
                    beep;
                    delete(app.currentSelectedRegion);
                    app.currentSelectedRegion = matlab.graphics.chart.decoration.ConstantRegion.empty;
                    app.resetSelectionState();
                    return;
                end

                app.isTagged(span) = true;
                app.updateRegionSelection(false);
                app.resetSelectionState();
            end
        end

        function handleKeyPress(app, src, event)
            switch lower(event.Key)
                case 's'
                    app.selectEyeMovementType('saccade');
                case 'd'
                    app.selectEyeMovementType('drift');
                case 'b'
                    app.selectEyeMovementType('blink');
                case 'escape'
                    if app.cutEnabled
                        app.setMode('edit');
                        return;
                    end
                    if app.editEnabled
                        app.clearSelectedRegions();
                        app.currentSelectedRegion = matlab.graphics.chart.decoration.ConstantRegion.empty;
                        app.resetSelectionState();
                        return;
                    end
                    if app.hasFirstPointSelected
                        delete(app.currentSelectedRegion);
                        app.currentSelectedRegion = matlab.graphics.chart.decoration.ConstantRegion.empty;
                    end
                    app.resetSelectionState();
                    if isempty(app.currentSelectedRegion)
                        return;
                    end
                    app.updateRegionSelection(false);
                case 'backspace'
                    if app.editEnabled
                        if isempty(app.selectedRegions)
                            return;
                        end
                        for i = 1:numel(app.selectedRegions)
                            r = app.selectedRegions(i);
                            if ~isvalid(r)
                                continue;
                            end
                            bounds = sort(r.Value);
                            app.isTagged(bounds(1):bounds(2)) = false;
                            delete(r);
                        end
                        app.selectedRegions = matlab.graphics.chart.decoration.ConstantRegion.empty;
                        app.currentSelectedRegion = matlab.graphics.chart.decoration.ConstantRegion.empty;
                        return;
                    end
                    if isempty(app.currentSelectedRegion)
                        return;
                    end
                    bounds = sort(app.currentSelectedRegion.Value);
                    app.isTagged(bounds(1):bounds(2)) = false;
                    delete(app.currentSelectedRegion);
                    app.currentSelectedRegion = matlab.graphics.chart.decoration.ConstantRegion.empty;
                case 'm'
                    if app.editEnabled
                        app.mergeAdjacentRegions();
                    end
                case 'shift'
                    app.isShiftDown = true;
                case 'c'
                    app.setMode('cut');
                case 'e'
                    app.setMode('edit');
                case 't'
                    app.setMode('tag');
            end
        end

        function handleKeyRelease(app, src, event)
            if strcmp(event.Key, 'shift')
                app.isShiftDown = false;
            end
        end

        function handleMouseMove(app, src, event)
            if app.cutEnabled
                x = clip(round(app.UIAxes.CurrentPoint(1)), 1, length(app.xData));
                app.CrosshairLine.Value = x;
                app.CrosshairLine.Visible = "on";
                % Mirror the cursor location in the micrometer view.
                plt_rng = -100:100;
                plt_idx = unique(clip(x + plt_rng, 1, length(app.xPlotHandle.XData)));
                app.xPlotHandle2.XData = plt_idx;
                app.xPlotHandle2.YData = app.xData(plt_idx);
                app.yPlotHandle2.XData = plt_idx;
                app.yPlotHandle2.YData = app.yData(plt_idx);
                app.MicrometerLine.Value = x;
                app.MicrometerLine.Visible = "on";
                return;
            end
            if app.editEnabled
                if ~isempty(app.currentSelectedRegion)
                    return;
                end
                x = clip(round(app.UIAxes.CurrentPoint(1)), 1, length(app.xData));
                % % Update micrometer view
                app.CrosshairLine.Value = x;
                plt_rng = -100:100;
                plt_idx = unique(clip(x + plt_rng, 1, length(app.xPlotHandle.XData)));
                app.xPlotHandle2.XData = plt_idx;
                app.xPlotHandle2.YData = app.xData(plt_idx);
                app.yPlotHandle2.XData = plt_idx;
                app.yPlotHandle2.YData = app.yData(plt_idx);
                app.MicrometerLine.Value = x;
                app.MicrometerLine.Visible = "on";
                return;
            end
            if ~app.hasFirstPointSelected
                x = clip(round(app.UIAxes.CurrentPoint(1)), 1, length(app.xData));
                if app.isTagged(x)
                    available = find(~app.isTagged);
                    if ~any(available)
                        return;
                    end
                    [~, closest] = min(abs(available - x));
                    x = available(closest);
                end

                % Update micrometer view
                app.CrosshairLine.Value = x;
                app.CrosshairLine.Visible = ~app.editEnabled;
                plt_rng = -100:100;
                plt_idx = unique(clip(x + plt_rng, 1, length(app.xPlotHandle.XData)));
                app.xPlotHandle2.XData = plt_idx;
                app.xPlotHandle2.YData = app.xData(plt_idx);
                app.yPlotHandle2.XData = plt_idx;
                app.yPlotHandle2.YData = app.yData(plt_idx);
                app.MicrometerLine.Value = x;
                app.MicrometerLine.Visible = "on";
            end
            if app.hasFirstPointSelected & ~isempty(app.currentSelectedRegion)
                x = round(app.UIAxes.CurrentPoint(1));
                x = clip(x, app.validSelectionBounds(1), app.validSelectionBounds(2));
                app.currentSelectedRegion.Value(2) = x;

                idx_sort = sort(app.currentSelectedRegion.Value);
                plt_idx = idx_sort(1):idx_sort(2);
                app.xPlotHandle2.XData = plt_idx;
                app.xPlotHandle2.YData = app.xData(plt_idx);
                app.yPlotHandle2.XData = plt_idx;
                app.yPlotHandle2.YData = app.yData(plt_idx);
                app.MicrometerLine.Visible = "off";
            end
        end

        function handleRegionClicked(app, src, event)
            if app.cutEnabled
                x = clip(round(app.UIAxes.CurrentPoint(1)), 1, length(app.xData));
                app.performCut(x);
                return;
            end
            if app.editEnabled
                % Multiselect: toggle the clicked region in/out of the
                % selection list. The most-recently clicked region becomes
                % the "current" one (drives type list + micrometer view).
                if app.isRegionSelected(src)
                    app.deselectRegion(src);
                    if isempty(app.selectedRegions)
                        app.currentSelectedRegion = matlab.graphics.chart.decoration.ConstantRegion.empty;
                    else
                        app.currentSelectedRegion = app.selectedRegions(end);
                    end
                else
                    app.selectRegion(src);
                    app.currentSelectedRegion = src;
                end
                app.resetSelectionState();
                if ~isempty(app.currentSelectedRegion)
                    cur = app.currentSelectedRegion;
                    % Sync the listbox to the clicked region without
                    % re-applying the type back onto the selection.
                    app.suppressTypeApply = true;
                    app.selectEyeMovementType(app.TypeListBox.Items{cur.UserData.typeIndex});
                    app.suppressTypeApply = false;
                    plt_idx = sort(cur.Value);
                    plt_idx = plt_idx(1):plt_idx(2);
                    app.xPlotHandle2.XData = plt_idx;
                    app.xPlotHandle2.YData = app.xData(plt_idx);
                    app.yPlotHandle2.XData = plt_idx;
                    app.yPlotHandle2.YData = app.yData(plt_idx);
                    app.MicrometerLine.Visible = "off";
                end
                return;
            end

            if ~isempty(app.currentSelectedRegion)
                app.updateRegionSelection(false)
            end
            app.currentSelectedRegion = src;
            app.updateRegionSelection(true);
            app.resetSelectionState();
            app.selectEyeMovementType(app.TypeListBox.Items{src.UserData.typeIndex});
        end

        function handleTypeChanged(app, ~, evt)
            if app.editEnabled && ~isempty(app.selectedRegions) && ~app.suppressTypeApply
                for i = 1:numel(app.selectedRegions)
                    r = app.selectedRegions(i);
                    if ~isvalid(r)
                        continue;
                    end
                    r.FaceColor = app.regionColors(evt.ValueIndex,:);
                    r.UserData.typeIndex = evt.ValueIndex;
                end
                return;
            end
            if isempty(app.currentSelectedRegion)
                return;
            end
            app.currentSelectedRegion.FaceColor = app.regionColors(evt.ValueIndex,:);
            app.currentSelectedRegion.UserData.typeIndex = evt.ValueIndex;
        end

        function handleClose(app, ~, ~)
            % The window's own close button (X) discards the trace on
            % screen, matching Cancel. Closing a window is not a commit.
            app.cancelApp();
        end

        function handleDone(app, ~, ~)
            % Done: commit the tags for this trace and hand control back to
            % the caller, leaving the window open so Load() can repopulate
            % it without building a new figure.
            app.regionTags = app.getCurrentTags();
            app.appAction = "done";
            uiresume(app.UIFigure);
        end

        function quitApp(app)
            % Quit: commit the tags for this trace, hand control back, and
            % close the window for good.
            app.regionTags = app.getCurrentTags();
            app.appAction = "quit";
            uiresume(app.UIFigure);
            delete(app.UIFigure);
        end

        function cancelApp(app)
            % Cancel: close the window and discard the trace on screen.
            % GetTags returns an empty event table, so a caller that saves
            % unconditionally stores nothing for this trace. Traces already
            % committed via Done are unaffected.
            app.regionTags = app.emptyEventTable();
            app.appAction = "cancel";
            uiresume(app.UIFigure);
            delete(app.UIFigure);
        end

        function handleSliderChanged(app, src, evt)
            samples = 1000;
            range = [-samples / 2, samples/2];
            L = length(app.xPlotHandle.XData);
            range = evt.Value * L + range;
            range = unique(clip(range, 1, length(app.xPlotHandle.XData)));
            app.UIAxes.XAxis.Limits = range;
        end

        function handleScroll(app, src, evt)
            slideAmout = app.Slider.Value + evt.VerticalScrollCount * evt.VerticalScrollAmount / 400;
            app.Slider.Value = clip(slideAmout, app.Slider.Limits(1), app.Slider.Limits(2));
            samples = 1000;
            range = [-samples / 2, samples/2];
            L = length(app.xPlotHandle.XData);
            range = app.Slider.Value * L + range;
            range = unique(clip(range, 1, length(app.xPlotHandle.XData)));
            app.UIAxes.XAxis.Limits = range;
            % app.UIAxes.YAxis(1).LimitsMode = 'auto';
        end

        % ========== Region Management ==========

        function updateRegionSelection(app, isSelected)
            if isempty(app.currentSelectedRegion)
                return;
            end
            if isSelected
                app.currentSelectedRegion.LineStyle = '-';
                app.currentSelectedRegion.LineWidth = 1;
                app.currentSelectedRegion.EdgeColor = 'k';
                app.currentSelectedRegion.FaceAlpha = app.alphaSelected;
            else
                app.currentSelectedRegion.LineStyle = 'none';
                app.currentSelectedRegion.EdgeColor = 'none';
                app.currentSelectedRegion.FaceAlpha = app.alphaUnselected;
                app.currentSelectedRegion = matlab.graphics.chart.decoration.ConstantRegion.empty;
            end
        end

        function tf = isRegionSelected(app, region)
            tf = false;
            for i = 1:numel(app.selectedRegions)
                if app.selectedRegions(i) == region
                    tf = true;
                    return;
                end
            end
        end

        function selectRegion(app, region)
            if app.isRegionSelected(region)
                return;
            end
            region.LineStyle = '-';
            region.LineWidth = 1;
            region.EdgeColor = 'k';
            region.FaceAlpha = app.alphaSelected;
            app.selectedRegions(end+1) = region;
        end

        function deselectRegion(app, region)
            % Remove from the selection list (logical) and reset styling
            % (visual). Tolerates an already-deleted handle.
            keep = true(1, numel(app.selectedRegions));
            for i = 1:numel(app.selectedRegions)
                if app.selectedRegions(i) == region
                    keep(i) = false;
                end
            end
            app.selectedRegions = app.selectedRegions(keep);
            if ~isvalid(region)
                return;
            end
            region.LineStyle = 'none';
            region.EdgeColor = 'none';
            region.FaceAlpha = app.alphaUnselected;
        end

        function clearSelectedRegions(app)
            regions = app.selectedRegions;
            app.selectedRegions = matlab.graphics.chart.decoration.ConstantRegion.empty;
            for i = 1:numel(regions)
                r = regions(i);
                if ~isvalid(r)
                    continue;
                end
                r.LineStyle = 'none';
                r.EdgeColor = 'none';
                r.FaceAlpha = app.alphaUnselected;
            end
        end

        function hregion = plotRegion(app, regionIndices, typeIndex)
            userData = struct(...
                "typeIndex", typeIndex, ...
                "region", [regionIndices(1), regionIndices(2)]);

            hregion = xregion(app.UIAxes, ...
                regionIndices(1), ...
                regionIndices(2), ...
                "FaceColor", app.regionColors(typeIndex,:), ...
                "FaceAlpha", app.alphaUnselected, ...
                "LineStyle", "none", ...
                "Layer", "top", ...
                "UserData", userData, ...
                'ButtonDownFcn', @(src, evt) app.handleRegionClicked(src, evt));
        end

        function updateIsTagged(app)
            app.isTagged = false(1, length(app.xData));
            regions = app.getRegions();
            for i = 1:length(regions)
                bounds = regions(i).Value;
                app.isTagged(bounds(1):bounds(2)) = true;
            end
        end

        function tags = getCurrentTags(app)
            % Returns an event table:
            %   start_idx | end_idx | event (string)
            % Merges touching same-type regions first, so tags read out at
            % Done/Quit are consolidated even if the user never pressed 'm'
            % or triggered a merge via backspace.
            app.mergeAdjacentRegions();
            regions = findobj(app.UIAxes.Children, 'type', 'constantregion');
            if isempty(regions)
                tags = app.emptyEventTable();
                return;
            end
            n = length(regions);
            start_idx = zeros(n, 1);
            end_idx = zeros(n, 1);
            event = strings(n, 1);
            for i = 1:n
                bounds = sort(regions(i).Value);
                start_idx(i) = bounds(1);
                end_idx(i) = bounds(2);
                event(i) = app.eyeMovementTypes(regions(i).UserData.typeIndex);
            end
            tags = table(start_idx, end_idx, event, ...
                'VariableNames', ["start_idx", "end_idx", "event"]);
            tags = sortrows(tags, "start_idx");
        end

        function T = emptyEventTable(~)
            T = table('Size', [0 3], ...
                'VariableTypes', {'double', 'double', 'string'}, ...
                'VariableNames', {'start_idx', 'end_idx', 'event'});
        end

        function clearRegions(app)
            regions = app.getRegions();
            if ~isempty(regions)
                delete(regions)
            end
            app.isTagged(:) = false;
        end

        function regions = getRegions(app)
            regions = findobj(app.UIAxes.Children, 'type', 'constantregion');
        end

        function mergeAdjacentRegions(app)
            % Merge consecutive regions that share the same type into a
            % single region. "Consecutive" means the gap between one
            % region's end and the next region's start is empty (i.e. they
            % touch or are immediately adjacent samples). Rebuilds the
            % merged regions from the current tags, then refreshes isTagged.
            regions = app.getRegions();
            if numel(regions) < 2
                return;
            end

            n = numel(regions);
            starts = zeros(n, 1);
            ends = zeros(n, 1);
            types = zeros(n, 1);
            for i = 1:n
                b = sort(regions(i).Value);
                starts(i) = b(1);
                ends(i) = b(2);
                types(i) = regions(i).UserData.typeIndex;
            end

            [starts, order] = sort(starts);
            ends = ends(order);
            types = types(order);

            % Greedily merge runs of same-type regions whose samples are
            % contiguous (next start <= current end + 1).
            mStart = starts(1);
            mEnd = ends(1);
            mType = types(1);
            merged = struct("start", {}, "end", {}, "type", {});
            for i = 2:n
                if types(i) == mType && starts(i) <= mEnd + 1
                    mEnd = max(mEnd, ends(i));
                else
                    merged(end+1) = struct("start", mStart, "end", mEnd, "type", mType); %#ok<AGROW>
                    mStart = starts(i);
                    mEnd = ends(i);
                    mType = types(i);
                end
            end
            merged(end+1) = struct("start", mStart, "end", mEnd, "type", mType);

            if numel(merged) == n
                return; % nothing merged
            end

            % Capture the sample ranges of the currently-selected regions so
            % the selection can be restored onto the rebuilt regions. Only
            % regions overlapping these ranges are re-selected (re-selecting
            % every rebuilt region was the cause of "all regions select").
            selRanges = zeros(numel(app.selectedRegions), 2);
            keep = 1;
            for i = 1:numel(app.selectedRegions)
                if ~isvalid(app.selectedRegions(i))
                    continue;
                end
                b = sort(app.selectedRegions(i).Value);
                selRanges(keep,:) = [b(1), b(2)];
                keep = keep + 1;
            end
            selRanges = selRanges(1:keep-1, :);

            delete(regions);
            app.selectedRegions = matlab.graphics.chart.decoration.ConstantRegion.empty;
            app.currentSelectedRegion = matlab.graphics.chart.decoration.ConstantRegion.empty;
            for i = 1:numel(merged)
                h = app.plotRegion([merged(i).start, merged(i).end], merged(i).type);
                if app.editEnabled
                    h.HitTest = "on";
                else
                    h.HitTest = "off";
                end
                overlapsSelection = any( ...
                    merged(i).start <= selRanges(:,2) & ...
                    merged(i).end   >= selRanges(:,1));
                if overlapsSelection
                    app.selectRegion(h);
                    app.currentSelectedRegion = h;
                end
            end
            app.updateIsTagged();
        end

        function resetSelectionState(app)
            app.CrosshairLine.Visible = ~app.editEnabled;
            app.hasFirstPointSelected = false;
        end

        function out = findValidBounds(app)
            % Bound the contiguous untagged gap containing the selection
            % anchor, so a drag in either direction cannot cross into an
            % existing tag. Derived directly from app.isTagged (the single
            % source of truth for occupied samples).
            anchor = app.currentSelectedRegion.Value(1);
            out = [1, length(app.xData)];

            % Nearest tagged sample to the left of the anchor.
            before = find(app.isTagged(1:anchor), 1, 'last');
            if ~isempty(before)
                out(1) = before + 1;
            end

            % Nearest tagged sample to the right of the anchor.
            after = anchor + find(app.isTagged(anchor+1:end), 1, 'first');
            if ~isempty(after)
                out(2) = after - 1;
            end
        end

        % ========== Data Visualization ==========

        function plotCurrentTrace(app)
            app.xPlotHandle.XData = 1:length(app.xData);
            app.xPlotHandle.YData = app.xData;
            app.yPlotHandle.XData = 1:length(app.yData);
            app.yPlotHandle.YData = app.yData;

            app.validSelectionBounds = [1, length(app.xData)];
            app.isTagged = false(1, length(app.xData));
            isBlink = false(1, length(app.xData));

            T = app.regionTags;
            for i = 1:height(T)
                typeIndex = find(matches(app.TypeListBox.Items, T.event(i)));
                if isempty(typeIndex)
                    continue;
                end
                h = app.plotRegion([T.start_idx(i), T.end_idx(i)], typeIndex);
                h.HitTest = "off";
                app.isTagged(T.start_idx(i):T.end_idx(i)) = true;
                if strcmp(T.event(i), "blink")
                    isBlink(T.start_idx(i):T.end_idx(i)) = true;
                end
            end

            app.updateYLimits(isBlink);
        end

        function updateYLimits(app, isBlink)
            % Scale the main axes' y-range from the non-blink samples only,
            % so a blink's pupil-loss artifact (often orders of magnitude
            % off) doesn't swamp the visible trace. Falls back to
            % auto-scaling if every sample is a blink.
            visible = ~isBlink;
            if ~any(visible)
                app.UIAxes.YAxis(1).LimitsMode = 'auto';
                return;
            end

            vals = [app.xData(visible), app.yData(visible)];
            vals = vals(isfinite(vals));
            if isempty(vals)
                app.UIAxes.YAxis(1).LimitsMode = 'auto';
                return;
            end

            lo = min(vals);
            hi = max(vals);
            if lo == hi
                pad = max(abs(lo), 1) * 0.1;
                lo = lo - pad;
                hi = hi + pad;
            else
                pad = (hi - lo) * 0.05;
                lo = lo - pad;
                hi = hi + pad;
            end

            app.UIAxes.YAxis(1).Limits = [lo, hi];
        end

        % ========== Selection Helpers ==========

        function selectEyeMovementType(app, type)
            if strcmp(type, app.TypeListBox.Value)
                return;
            end
            previousValue = app.TypeListBox.Value;
            previousIndex = app.TypeListBox.ValueIndex;
            app.TypeListBox.Value = type;
            evt = matlab.ui.eventdata.ValueChangedData(...
                app.TypeListBox.Value, ...
                previousValue, ...
                'ValueIndex', app.TypeListBox.ValueIndex, ...
                'PreviousValueIndex', previousIndex);
            app.handleTypeChanged(app.TypeListBox, evt);
        end

        % ========== Interaction Modes ==========

        function toggleZoom(app)
            if app.zoomEnabled
                zoom(app.UIAxes, 'off');
            else
                zoom(app.UIAxes, 'on');
            end
            app.zoomEnabled = ~app.zoomEnabled;
            app.panEnabled = false;
        end

        function togglePan(app)
            if app.panEnabled
                pan(app.UIAxes, 'off');
            else
                pan(app.UIAxes, 'on');
            end
            app.panEnabled = ~app.panEnabled;
            app.zoomEnabled = false;
        end

        function setMode(app, mode)
            % Switch to one of the three top-level modes: 'tag', 'edit', or
            % 'cut'. Each mode is mutually exclusive. Any in-progress
            % selection or multi-selection is cleared on every transition so
            % a stray drag/click left over from the previous mode can't act.
            mode = lower(mode);

            % Tear down whatever the previous mode left behind.
            if app.hasFirstPointSelected && ~isempty(app.currentSelectedRegion)
                delete(app.currentSelectedRegion);
            end
            app.currentSelectedRegion = matlab.graphics.chart.decoration.ConstantRegion.empty;
            app.clearSelectedRegions();
            app.hasFirstPointSelected = false;
            app.MicrometerLine.Visible = "off";

            app.editEnabled = strcmp(mode, 'edit');
            app.cutEnabled  = strcmp(mode, 'cut');

            regions = findobj(app.UIAxes.Children, 'type', 'constantregion');

            switch mode
                case 'tag'
                    % Tag mode: regions are not clickable, crosshair follows
                    % the cursor as a solid line for placing new tags. Turn
                    % off zoom/pan so clicks place tags.
                    pan(app.UIAxes, 'off');
                    zoom(app.UIAxes, 'off');
                    app.zoomEnabled = false;
                    app.panEnabled = false;
                    disableDefaultInteractivity(app.UIAxes);
                    set(regions, "HitTest", "off");
                    app.CrosshairLine.LineStyle = "-";
                    app.CrosshairLine.Visible = "on";
                    app.CrosshairLine.HitTest = "off";
                    app.CrosshairLine.Layer = "bottom";
                case 'edit'
                    % Edit mode: regions clickable for (multi)select; no
                    % crosshair.
                    set(regions, "HitTest", "on");
                    app.CrosshairLine.LineStyle = "-";
                    app.CrosshairLine.Visible = "off";
                    app.CrosshairLine.HitTest = "off";
                    app.CrosshairLine.Layer = "bottom";
                case 'cut'
                    % Cut mode: regions clickable (so they can be split) and a
                    % dotted crosshair follows the cursor to mark the cut.
                    set(regions, "HitTest", "on");
                    app.CrosshairLine.LineStyle = ":";
                    app.CrosshairLine.Visible = "on";
                    app.CrosshairLine.HitTest = "off";
                    app.CrosshairLine.Layer = "top";
            end

            app.resetSelectionState();
            app.updateModeLabel();
        end

        function updateModeLabel(app)
            if app.cutEnabled
                name = "Cut";
            elseif app.editEnabled
                name = "Edit";
            else
                name = "Tag";
            end
            app.ModeLabel.Text = "Mode: " + name;
        end

        function performCut(app, cutIndex)
            % Split the region containing cutIndex into two adjacent regions
            % of the same type at cutIndex. The left region ends at cutIndex,
            % the right begins at cutIndex+1. No-op if cutIndex isn't inside a
            % region or sits at a boundary (nothing to split off).
            cutIndex = clip(round(cutIndex), 1, length(app.xData));
            target = matlab.graphics.chart.decoration.ConstantRegion.empty;
            regions = app.getRegions();
            for i = 1:numel(regions)
                b = sort(regions(i).Value);
                if cutIndex >= b(1) && cutIndex <= b(2)
                    target = regions(i);
                    break;
                end
            end
            if isempty(target)
                beep;
                return;
            end

            bounds = sort(target.Value);
            typeIndex = target.UserData.typeIndex;
            if cutIndex <= bounds(1) || cutIndex >= bounds(2)
                % Cut at or outside an edge would yield an empty piece.
                beep;
                return;
            end

            delete(target);
            left = app.plotRegion([bounds(1), cutIndex], typeIndex);
            right = app.plotRegion([cutIndex + 1, bounds(2)], typeIndex);
            % Keep regions clickable so they can be cut again.
            set([left, right], "HitTest", "on");
            app.updateIsTagged();
        end
    end

    % App Initialization and Construction
    methods (Access = public)

        function app = EMTagApp(xy_deg, events)
            % EMTagApp  Manual eye-movement tagging app.
            %
            %   app = EMTagApp(xy_deg)
            %   app = EMTagApp(xy_deg, events)
            %
            %   xy_deg - (2 x N) gaze position trace. Row 1 = horizontal (x),
            %            Row 2 = vertical (y). Same layout as DETECT_EMS' input.
            %   events - Event table (columns start_idx, end_idx, event)
            %            used to pre-populate the app with detected events
            %            for manual review/correction. Defaults to an empty
            %            table. GetTags returns the (edited) events in this
            %            same format. DETECT_EMS' extra `info` column, if
            %            present, is ignored: per-event stats derive from
            %            the boundaries and go stale once they are edited.
            arguments
                xy_deg  (2,:) double
                events  table = table('Size', [0 3], ...
                    'VariableTypes', {'double', 'double', 'string'}, ...
                    'VariableNames', {'start_idx', 'end_idx', 'event'})
            end
            app.xData = xy_deg(1,:);
            app.yData = xy_deg(2,:);
            app.regionTags = events;

            app.UIFigure = uifigure("Name", "EM Tag App", "Position", [0 0 1280 720]);
            gridLayout = uigridlayout(app.UIFigure);
            app.GridMain = gridLayout;
            gridLayout.RowHeight = {22, '1x', 'fit', '0.6x', 68};
            gridLayout.ColumnWidth = {220, '1x'};
            app.UIFigure.WindowScrollWheelFcn = @(src, evt) app.handleScroll(src, evt);

            app.ModeLabel = uilabel(gridLayout, ...
                'Text', 'Mode: Tag', ...
                'FontWeight', 'bold', ...
                'FontSize', 14, ...
                'HorizontalAlignment', 'center', ...
                'VerticalAlignment', 'center');
            app.ModeLabel.Layout.Row = 1;
            app.ModeLabel.Layout.Column = 1;

            app.TypeListBox = uilistbox(gridLayout, ...
                "Items", app.eyeMovementTypes, ...
                "ValueChangedFcn", @(src, val) app.handleTypeChanged(src, val));
            app.TypeListBox.Layout.Row = 2;
            app.TypeListBox.Layout.Column = 1;

            app.regionColors = parula(length(app.eyeMovementTypes));

            for i = 1:height(app.regionColors)
                style = uistyle(...
                    'BackgroundColor', (1 - app.alphaUnselected) + app.alphaUnselected * app.regionColors(i,:));
                addStyle(app.TypeListBox, style, 'item', i);
            end

            % Keyboard shortcuts reference (bottom-left)
            shortcuts = [
                "Shortcuts"
                ""
                "s         Saccade type"
                "d         Drift type"
                "b         Blink type"
                ""
                "t         Tag mode"
                "e         Edit mode"
                "c         Cut mode"
                ""
                "m         Merge adjacent (edit)"
                "Esc       Cancel selection"
                "Backspace Delete region"
                ""
                "Ctrl+Z    Zoom"
                "Ctrl+G    Pan"
                ];
            app.ShortcutsLabel = uilabel(gridLayout, ...
                "Text", shortcuts, ...
                "FontName", "monospaced", ...
                "FontSize", 11, ...
                "VerticalAlignment", "top");
            app.ShortcutsLabel.Layout.Row = [3 4];
            app.ShortcutsLabel.Layout.Column = 1;

            app.ButtonGrid = uigridlayout(gridLayout, [1 3]);
            app.ButtonGrid.Layout.Row = 5;
            app.ButtonGrid.Layout.Column = 1;
            app.ButtonGrid.ColumnWidth = {'1x', '1x', '1x'};
            app.ButtonGrid.Padding = [0 0 0 0];

            app.DoneButton = uibutton(app.ButtonGrid, "push", ...
                "Text", "Done", ...
                "ButtonPushedFcn", @(src, evt) app.handleDone(src, evt));
            app.DoneButton.Layout.Row = 1;
            app.DoneButton.Layout.Column = 1;

            app.QuitButton = uibutton(app.ButtonGrid, "push", ...
                "Text", "Quit", ...
                "ButtonPushedFcn", @(src, evt) app.quitApp());
            app.QuitButton.Layout.Row = 1;
            app.QuitButton.Layout.Column = 2;

            app.CancelButton = uibutton(app.ButtonGrid, "push", ...
                "Text", "Cancel", ...
                "ButtonPushedFcn", @(src, evt) app.cancelApp());
            app.CancelButton.Layout.Row = 1;
            app.CancelButton.Layout.Column = 3;

            % Main axes
            app.UIAxes = uiaxes(gridLayout);
            app.UIAxes.Layout.Row = [1 2];
            app.UIAxes.Layout.Column = 2;
            set(app.UIAxes, 'LineWidth', 1.5, 'FontSize', 14, 'Box', 'off', 'TickDir', 'out');

            % Plot initial plots
            plotProperties = {
                'LineWidth', 1.5, ...
                'LineStyle', '-', ...
                'Marker', '.', ...
                'MarkerSize', 15};
            app.UIAxes.NextPlot = "add";
            app.xPlotHandle = plot(app.UIAxes, 0, plotProperties{:});
            app.xPlotHandle.HitTest = "off";
            yyaxis(app.UIAxes, "right");
            app.yPlotHandle = plot(app.UIAxes, 0, plotProperties{:});
            app.yPlotHandle.HitTest = "off";
            linkprop([app.UIAxes.YAxis],'Limits');
            app.UIAxes.Toolbar.Visible = 'off';

            % Slider (for side scrolling)
            app.Slider = uislider(gridLayout, "MajorTicks", [], "MinorTicks", [], "Limits", [0 1]);
            app.Slider.Layout.Row = 3;
            app.Slider.Layout.Column = 2;
            app.Slider.ValueChangedFcn = @(src, evt) app.handleSliderChanged(src, evt);

            % Secondary axes
            app.UIAxes2 = uiaxes(gridLayout);
            app.UIAxes2.Layout.Row = 4;
            app.UIAxes2.Layout.Column = 2;
            set(app.UIAxes2, 'LineWidth', 1.5, 'FontSize', 14, 'Box', 'off', 'TickDir', 'out', 'XLimitMethod', 'tight');

            app.UIAxes2.NextPlot = "add";
            app.xPlotHandle2 = plot(app.UIAxes2, 0, plotProperties{:});
            app.xPlotHandle2.HitTest = "off";
            yyaxis(app.UIAxes2, "right");
            app.yPlotHandle2 = plot(app.UIAxes2, 0, plotProperties{:});
            app.yPlotHandle2.HitTest = "off";
            linkprop([app.UIAxes2.YAxis],'Limits');
            app.UIAxes2.Toolbar.Visible = 'off';

            app.MicrometerLine = xline(app.UIAxes2,0, 'LineWidth', 2, 'Color', 'k', 'Alpha', 1);

            app.plotCurrentTrace();
            app.mergeAdjacentRegions();

            app.CrosshairLine = xline(app.UIAxes, 0, 'LineWidth', 1);
            app.CrosshairLine.Visible = "on";
            app.CrosshairLine.HitTest = "off";

            % Keyboard shortcut menu
            app.Menu = uimenu('Parent', app.UIFigure, 'Label', 'Hot Keys');
            uimenu('Parent', app.Menu, 'Label', 'Zoom', 'Accelerator', 'z', 'Callback', @(src, evt) app.toggleZoom());
            uimenu('Parent', app.Menu, 'Label', 'Pan', 'Accelerator', 'g', 'Callback', @(src, evt) app.togglePan());
            uimenu('Parent', app.Menu, 'Label', 'Tag', 'Accelerator', 't', 'Callback', @(src, evt) app.setMode('tag'));

            % Set callbacks
            app.UIAxes.ButtonDownFcn = @(src, evt) app.handleMousePress(src, evt);
            % app.UIAxes.Mous
            app.UIFigure.WindowKeyPressFcn = @(src, evt) app.handleKeyPress(src, evt);
            app.UIFigure.WindowKeyReleaseFcn = @(src, evt) app.handleKeyRelease(src, evt);
            app.UIFigure.WindowButtonMotionFcn = @(src, evt) app.handleMouseMove(src, evt);
            app.UIFigure.CloseRequestFcn = @(src, evt) app.handleClose(src, evt);
        end

        function tags = GetTags(app)
            % Events for the trace that was on screen when the app last
            % handed control back. Empty after Cancel.
            tags = app.regionTags;
        end

        function tf = IsOpen(app)
            % True while the window is still up and ready for another
            % Load(). False once Quit or Cancel closed it, which is the
            % signal for a caller's loop to stop.
            tf = isvalid(app.UIFigure);
        end

        function action = GetAction(app)
            % "done"   - Done pressed. Tags committed, window still open.
            % "quit"   - Quit pressed. Tags committed, window closed.
            % "cancel" - Cancel pressed or window closed via its X button.
            %            Tags discarded (GetTags returns empty), window
            %            closed.
            % Callers that only need to know whether to keep going can use
            % IsOpen() and save GetTags() unconditionally.
            action = app.appAction;
        end

        function Wait(app)
            % uiwait/uiresume, not waitfor(app.UIFigure): Done must be able
            % to release the caller without destroying the figure, so the
            % next Load() can repopulate the same window.
            uiwait(app.UIFigure);
        end

        function Load(app, xy_deg, events)
            % Load  Repopulate the open app with a new trace, without
            % closing and reopening the window.
            %
            %   app.Load(xy_deg)
            %   app.Load(xy_deg, events)
            %
            % Same arguments as the constructor. Check IsOpen() first:
            % Quit and Cancel both close the window, and loading into a
            % closed window is an error.
            arguments
                app
                xy_deg  (2,:) double
                events  table = table('Size', [0 3], ...
                    'VariableTypes', {'double', 'double', 'string'}, ...
                    'VariableNames', {'start_idx', 'end_idx', 'event'})
            end

            if ~app.IsOpen()
                error('EMTagApp:Load:WindowClosed', ...
                    'Cannot Load into a closed EMTagApp window.');
            end

            app.clearRegions();
            app.currentSelectedRegion = matlab.graphics.chart.decoration.ConstantRegion.empty;
            app.selectedRegions = matlab.graphics.chart.decoration.ConstantRegion.empty;
            app.hasFirstPointSelected = false;

            app.xData = xy_deg(1,:);
            app.yData = xy_deg(2,:);
            app.regionTags = events;

            app.plotCurrentTrace();
            app.mergeAdjacentRegions();

            app.Slider.Value = 0;
            app.UIAxes.XAxis.Limits = [1, length(app.xData)];

            app.setMode('tag');
        end

        function delete(app)
            if isvalid(app.UIFigure)
                delete(app.UIFigure);
            end
        end
    end
end
