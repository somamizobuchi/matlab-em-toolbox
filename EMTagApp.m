classdef EMTagApp < matlab.apps.AppBase

    % UI Components
    properties (Access = private)
        UIFigure                matlab.ui.Figure
        UIAxes                  matlab.ui.control.UIAxes
        UIAxes2                 matlab.ui.control.UIAxes
        GridMain                matlab.ui.container.GridLayout
        TypeListBox             matlab.ui.control.ListBox
        LoadFileButton          matlab.ui.control.Button
        NextButton              matlab.ui.control.Button
        PrevButton              matlab.ui.control.Button
        CrosshairLine           matlab.graphics.chart.decoration.ConstantLine
        MicrometerLine          matlab.graphics.chart.decoration.ConstantLine
        Menu                    matlab.ui.container.Menu
        Slider                  matlab.ui.control.Slider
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
        xDataTraces             cell
        yDataTraces             cell
        regionTags              (1,:) cell = {}
        currentTraceIndex       (1,1) double = 1
    end

    % Region Selection and Configuration
    properties (Access = private)
        hasFirstPointSelected   logical = false
        temporarySelection      (1,:) struct = struct("start", nan, "end", nan, "type", "")
        currentSelectedRegion   matlab.graphics.chart.decoration.ConstantRegion
        validSelectionBounds    (1,2) double {mustBeInteger, mustBePositive} = [1 1]
        isTagged                (1,:) logical = false(1,1);
        eyeMovementTypes        string = ["saccade", "drift", "blink"]
        regionColors            (:,3) double = []
        alphaUnselected         double = 0.25
        alphaSelected           double = 0.4
    end

    % Interaction Modes
    properties (Access = private)
        zoomEnabled             logical = false
        panEnabled              logical = false
        isShiftDown             logical = false
        editEnabled             logical = false
    end

    methods (Access = private)

        % ========== Input Handling and Callbacks ==========

        function handleMousePress(app, src, event)
            mouseX = event.IntersectionPoint(1);
            xData = app.xPlotHandle.XData;
            [~, clickedIndex] = min(abs(xData - mouseX));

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

                app.currentSelectedRegion.Value = sort(app.currentSelectedRegion.Value, "ascend");
                app.isTagged(app.currentSelectedRegion.Value(1):app.currentSelectedRegion.Value(2)) = true;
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
                    if isempty(app.currentSelectedRegion)
                        return;
                    end
                    delete(app.currentSelectedRegion);
                    app.currentSelectedRegion = matlab.graphics.chart.decoration.ConstantRegion.empty;
                case 'shift'
                    app.isShiftDown = true;
                case 'e'
                    app.toggleEditMode();
            end
        end

        function handleKeyRelease(app, src, event)
            if strcmp(event.Key, 'shift')
                app.isShiftDown = false;
            end
        end

        function handleMouseMove(app, src, event)
            if app.editEnabled
                x = clip(round(app.UIAxes.CurrentPoint(1)), 1, length(app.xDataTraces{app.currentTraceIndex}));
                % % Update micrometer view
                app.CrosshairLine.Value = x;
                plt_rng = -100:100;
                plt_idx = unique(clip(x + plt_rng, 1, length(app.xPlotHandle.XData)));
                app.xPlotHandle2.XData = plt_idx;
                app.xPlotHandle2.YData = app.xDataTraces{app.currentTraceIndex}(plt_idx);
                app.yPlotHandle2.XData = plt_idx;
                app.yPlotHandle2.YData = app.yDataTraces{app.currentTraceIndex}(plt_idx);
                app.MicrometerLine.Value = x;
                app.MicrometerLine.Visible = "on";
                return;
            end
            if ~app.hasFirstPointSelected
                x = clip(round(app.UIAxes.CurrentPoint(1)), 1, length(app.xDataTraces{app.currentTraceIndex}));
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
                app.CrosshairLine.Visible = "on";
                plt_rng = -100:100;
                plt_idx = unique(clip(x + plt_rng, 1, length(app.xPlotHandle.XData)));
                app.xPlotHandle2.XData = plt_idx;
                app.xPlotHandle2.YData = app.xDataTraces{app.currentTraceIndex}(plt_idx);
                app.yPlotHandle2.XData = plt_idx;
                app.yPlotHandle2.YData = app.yDataTraces{app.currentTraceIndex}(plt_idx);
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
                app.xPlotHandle2.YData = app.xDataTraces{app.currentTraceIndex}(plt_idx);
                app.yPlotHandle2.XData = plt_idx;
                app.yPlotHandle2.YData = app.yDataTraces{app.currentTraceIndex}(plt_idx);
                app.MicrometerLine.Visible = "off";
            end
        end

        function handleRegionClicked(app, src, event)
            if ~isempty(app.currentSelectedRegion)
                app.updateRegionSelection(false)
            end
            app.currentSelectedRegion = src;
            app.updateRegionSelection(true);
            app.resetSelectionState();
            app.selectEyeMovementType(app.TypeListBox.Items{src.UserData.typeIndex});
        end

        function handleTypeChanged(app, ~, evt)
            if isempty(app.currentSelectedRegion)
                return;
            end
            app.currentSelectedRegion.FaceColor = app.regionColors(evt.ValueIndex,:);
            app.currentSelectedRegion.UserData.typeIndex = evt.ValueIndex;
        end

        function handleNavigationButtonPush(app, src, ~)
            app.regionTags{app.currentTraceIndex} = app.getCurrentTags();
            app.updateRegionSelection(false);
            newIndex = app.currentTraceIndex;
            if src == app.NextButton
                newIndex = newIndex + 1;
            else
                newIndex = newIndex - 1;
            end
            newIndex = clip(newIndex, 1, length(app.xDataTraces));
            if (newIndex == app.currentTraceIndex)
                return;
            end

            app.updateNavigationButtonStates(newIndex);
            app.currentTraceIndex = newIndex;
            app.resetSelectionState();
            app.clearRegions();
            app.plotCurrentTrace();
        end

        function handleClose(app, ~, ~)
            app.regionTags{app.currentTraceIndex} = app.getCurrentTags();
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
            slideAmout = app.Slider.Value + evt.VerticalScrollCount * evt.VerticalScrollAmount / 100;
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
                app.currentSelectedRegion.FaceAlpha = app.alphaUnselected;
                app.currentSelectedRegion = matlab.graphics.chart.decoration.ConstantRegion.empty;
            end
        end

        function valid = isValidIndex(app, index)
            regions = findobj(app.UIAxes.Children, 'type', 'constantregion');
            if isempty(regions)
                valid = true;
                return;
            end
            bds = cat(1, regions.Value);
            valid = ~any(isbetween(index, bds(:,1), bds(:,2), "closed"));
        end

        function valid = isValidRegion(app, regionIndices)
            regions = findobj(app.UIAxes.Children, 'type', 'constantregion');
            regions = regions(regions ~= app.currentSelectedRegion);
            if isempty(regions)
                valid = true;
                return;
            end
            regionData = cat(1, regions.UserData);
            existingRegions = cat(1, regionData.region);
            for i = 1:height(existingRegions)
                isSeparated = (regionIndices(2) < existingRegions(i,1)) || (existingRegions(i,2) < regionIndices(1));
                if ~isSeparated
                    valid = false;
                    return;
                end
            end
            valid = true;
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
            app.isTagged = false(1, length(app.xDataTraces{app.currentTraceIndex}));
            regions = app.getRegions();
            for i = 1:length(regions)
                bounds = regions(i).Value;
                app.isTagged(bounds(1):bounds(2)) = true;
            end
        end

        function tags = getCurrentTags(app)
            regions = findobj(app.UIAxes.Children, 'type', 'constantregion');
            if isempty(regions)
                tags = [];
                return;
            end
            regionData = [regions.UserData];
            tags = [];
            for i = 1:length(regionData)
                tag = struct("type", app.eyeMovementTypes(regionData(i).typeIndex), ...
                    "start_idx", regionData(i).region(1), ...
                    "end_idx", regionData(i).region(2));
                tags = cat(2, tags, tag);
            end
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

        function resetSelectionState(app)
            app.CrosshairLine.Visible = true;
            app.hasFirstPointSelected = false;
        end

        function out = findValidBounds(app)
            out = [1, length(app.xDataTraces{app.currentTraceIndex})];
            regions = app.getRegions();
            regions = regions(regions ~= app.currentSelectedRegion);
            if isempty(regions)
                return;
            end
            bds = cat(1, regions.Value);

            % Find the maximum end value of regions that end before or at current start
            regions_before = bds(:,2) <= app.currentSelectedRegion.Value(1);
            if any(regions_before)
                out(1) = max(bds(regions_before, 2)) + 1;
            end

            % Find the minimum start value of regions that start at or after current end
            regions_after = bds(:,1) >= app.currentSelectedRegion.Value(2);
            if any(regions_after)
                out(2) = min(bds(regions_after, 1)) - 1;
            end
        end

        % ========== Data Visualization ==========

        function plotCurrentTrace(app)
            traceIndex = app.currentTraceIndex;
            app.xPlotHandle.XData = 1:length(app.xDataTraces{traceIndex});
            app.xPlotHandle.YData = app.xDataTraces{traceIndex};
            app.yPlotHandle.XData = 1:length(app.yDataTraces{traceIndex});
            app.yPlotHandle.YData = app.yDataTraces{traceIndex};
            
            app.validSelectionBounds = [1, length(app.xDataTraces{traceIndex})];
            app.isTagged = false(1, length(app.xDataTraces{traceIndex}));

            for i = 1:length(app.regionTags{traceIndex})
                tag = app.regionTags{traceIndex}(i);
                typeIndex = find(matches(app.TypeListBox.Items, tag.type));
                h = app.plotRegion([tag.start_idx, tag.end_idx], typeIndex);
                h.HitTest = "off";
                app.isTagged(tag.start_idx:tag.end_idx) = true;
            end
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

        function updateNavigationButtonStates(app, traceIndex)
            if traceIndex == length(app.xDataTraces)
                app.NextButton.Enable = false;
            else
                app.NextButton.Enable = true;
            end

            if traceIndex == 1
                app.PrevButton.Enable = false;
            else
                app.PrevButton.Enable = true;
            end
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

        function toggleTagging(app)
            pan(app.UIAxes, 'off');
            zoom(app.UIAxes, 'off');
            app.zoomEnabled = false;
            app.panEnabled = false;
            disableDefaultInteractivity(app.UIAxes);
        end

        function toggleEditMode(app)
            app.editEnabled = ~app.editEnabled;
            if app.editEnabled
                app.resetSelectionState();
                regions = findobj(app.UIAxes.Children, 'type', 'constantregion');
                set(regions, "HitTest", "on");
                app.CrosshairLine.Visible = "on";
                app.CrosshairLine.HitTest = "off";
                app.CrosshairLine.Layer = "bottom";
            else
                regions = findobj(app.UIAxes.Children, 'type', 'constantregion');
                set(regions, "HitTest", "off");
                app.resetSelectionState();
                app.updateRegionSelection(false);
            end
        end

        % ========== Input Validation ==========

        function checkValidInput(app, xTraces, yTraces)
            arguments
                app             EMTagApp
                xTraces (1,:)   cell
                yTraces (1,:)   cell
            end
            if length(xTraces) ~= length(yTraces)
                error("Inputs xTraces and yTraces must be the same length");
            end

            if ~all(cellfun(@isvector, xTraces) & cellfun(@isvector, yTraces))
                error("All elements in xTraces and yTraces must be vectors");
            end

            if ~all(cellfun(@length, xTraces) == cellfun(@length, yTraces))
                error("Each corresponding elements in xTraces and yTraces must be of the same length");
            end
        end
    end

    % App Initialization and Construction
    methods (Access = public)

        function app = EMTagApp(xDataTraces, yDataTraces, regionTags)
            arguments
                xDataTraces (1,:) cell
                yDataTraces (1,:) cell
                regionTags  (1,:) cell = {}
            end
            app.checkValidInput(xDataTraces, yDataTraces);
            app.xDataTraces = xDataTraces;
            app.yDataTraces = yDataTraces;

            app.UIFigure = uifigure("Name", "EM Tag App", "Position", [0 0 1280 720]);
            gridLayout = uigridlayout(app.UIFigure);
            app.GridMain = gridLayout;
            gridLayout.RowHeight = {22, '1x', 'fit', '0.6x', 'fit'};
            gridLayout.ColumnWidth = {150, '1x'};
            app.UIFigure.WindowScrollWheelFcn = @(src, evt) app.handleScroll(src, evt);

            app.LoadFileButton = uibutton(gridLayout, ...
                'Text', 'Load File');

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

            buttonGridLayout = uigridlayout(gridLayout, [1, 2]);
            buttonGridLayout.Layout.Row = 5;
            buttonGridLayout.Layout.Column = 2;
            app.PrevButton = uibutton(buttonGridLayout, ...
                'Text', 'Previous', ...
                'ButtonPushedFcn', @(src, evt) app.handleNavigationButtonPush(src, evt));
            app.NextButton = uibutton(buttonGridLayout, ...
                'Text', 'Next', ...
                'ButtonPushedFcn', @(src, evt) app.handleNavigationButtonPush(src, evt));

            app.updateNavigationButtonStates(app.currentTraceIndex);

            if isempty(regionTags)
                app.regionTags = cell(1, length(app.xDataTraces));
            else
                app.regionTags = regionTags;
            end

            app.plotCurrentTrace();

            app.CrosshairLine = xline(app.UIAxes, 0, 'LineWidth', 1);
            app.CrosshairLine.Visible = "on";
            app.CrosshairLine.HitTest = "off";

            % Keyboard shortcut menu
            app.Menu = uimenu('Parent', app.UIFigure, 'Label', 'Hot Keys');
            uimenu('Parent', app.Menu, 'Label', 'Zoom', 'Accelerator', 'z', 'Callback', @(src, evt) app.toggleZoom());
            uimenu('Parent', app.Menu, 'Label', 'Pan', 'Accelerator', 'g', 'Callback', @(src, evt) app.togglePan());
            uimenu('Parent', app.Menu, 'Label', 'Tag', 'Accelerator', 't', 'Callback', @(src, evt) app.toggleTagging());

            % Set callbacks
            app.UIAxes.ButtonDownFcn = @(src, evt) app.handleMousePress(src, evt);
            % app.UIAxes.Mous
            app.UIFigure.WindowKeyPressFcn = @(src, evt) app.handleKeyPress(src, evt);
            app.UIFigure.WindowKeyReleaseFcn = @(src, evt) app.handleKeyRelease(src, evt);
            app.UIFigure.WindowButtonMotionFcn = @(src, evt) app.handleMouseMove(src, evt);
            app.UIFigure.CloseRequestFcn = @(src, evt) app.handleClose(src, evt);
        end

        function tags = GetTags(app)
            tags = app.regionTags;
        end

        function Wait(app)
            waitfor(app.UIFigure)
        end

        function delete(app)
            delete(app.UIFigure);
        end
    end
end