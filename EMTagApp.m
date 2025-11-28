classdef EMTagApp < matlab.apps.AppBase

    % UI Components
    properties (Access = private)
        UIFigure                matlab.ui.Figure
        UIAxes                  matlab.ui.control.UIAxes
        GridMain                matlab.ui.container.GridLayout
        TypeListBox             matlab.ui.control.ListBox
        LoadFileButton          matlab.ui.control.Button
        NextButton              matlab.ui.control.Button
        PrevButton              matlab.ui.control.Button
        CrosshairLine           matlab.graphics.chart.decoration.ConstantLine
        Menu                    matlab.ui.container.Menu
    end

    % Plot Handles
    properties (Access = private)
        xPlotHandle
        yPlotHandle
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
        eyeMovementTypes        string = ["saccade", "drift", "blink"]
        regionColors            (:,3) double = []
        alphaUnselected         double = 0.25
        alphaSelected           double = 0.4
    end

    % Interaction Modes
    properties (Access = private)
        zoomEnabled             logical = false
        panEnabled              logical = false
    end

    methods (Access = private)

        % ========== Input Handling and Callbacks ==========

        function handleMousePress(app, src, event)
            mouseX = event.IntersectionPoint(1);
            xData = app.xPlotHandle.XData;
            [~, clickedIndex] = min(abs(xData - mouseX));

            app.updateRegionSelection(false);

            if ~app.hasFirstPointSelected
                if ~app.isValidIndex(clickedIndex)
                    warning("Selected overlapping region!");
                    beep;
                    return;
                end
                app.temporarySelection.type = app.TypeListBox.ValueIndex;
                app.temporarySelection.start = clickedIndex;
                app.hasFirstPointSelected = true;
                app.CrosshairLine.Value = app.xPlotHandle.XData(clickedIndex);
                app.CrosshairLine.Visible = "on";
            else
                if clickedIndex == app.temporarySelection.start
                    warning("Must choose different x-location");
                    beep;
                    return;
                end
                app.temporarySelection.end = clickedIndex;
                regionIndices = [app.temporarySelection.start, app.temporarySelection.end];
                regionIndices = sort(regionIndices);

                if ~app.isValidRegion(regionIndices)
                    warning("Selected overlapping region!");
                    beep;
                    return;
                end

                app.currentSelectedRegion = app.plotRegion(regionIndices, app.TypeListBox.ValueIndex);
                app.updateRegionSelection(true);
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
                    zoom(app.UIAxes, 'off');
                    disableDefaultInteractivity(app.UIAxes);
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
            regionData = cat(1, regions.UserData);
            regionIndices = cat(1, regionData.region);
            valid = ~any(isbetween(index, regionIndices(:,1), regionIndices(:,2), "closed"));
        end

        function valid = isValidRegion(app, regionIndices)
            regions = findobj(app.UIAxes.Children, 'type', 'constantregion');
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
            if regionIndices(1) > 1
                timePadding = abs(diff(app.xPlotHandle.XData([regionIndices(1)-1, regionIndices(1)]))) * 0.25;
                timeStart = app.xPlotHandle.XData(regionIndices(1)) - timePadding;
            else
                timeStart = app.xPlotHandle.XData(regionIndices(1));
            end

            if regionIndices(2) < length(app.xPlotHandle.XData)
                timePadding = abs(diff(app.xPlotHandle.XData([regionIndices(2), regionIndices(2)+1]))) * 0.25;
                timeEnd = app.xPlotHandle.XData(regionIndices(2)) + timePadding;
            else
                timeEnd = app.xPlotHandle.XData(regionIndices(2));
            end

            userData = struct(...
                "typeIndex", typeIndex, ...
                "region", [regionIndices(1), regionIndices(2)]);

            hregion = xregion(app.UIAxes, ...
                timeStart, ...
                timeEnd, ...
                "FaceColor", app.regionColors(typeIndex,:), ...
                "FaceAlpha", app.alphaUnselected, ...
                "LineStyle", "none", ...
                "Layer", "top", ...
                "UserData", userData, ...
                'ButtonDownFcn', @(src, evt) app.handleRegionClicked(src, evt));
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
            regions = findobj(app.UIAxes.Children, 'type', 'constantregion');
            if ~isempty(regions)
                delete(regions)
            end
        end

        function resetSelectionState(app)
            app.CrosshairLine.Visible = false;
            app.hasFirstPointSelected = false;
            app.temporarySelection = struct();
        end

        % ========== Data Visualization ==========

        function plotCurrentTrace(app)
            traceIndex = app.currentTraceIndex;
            app.xPlotHandle.XData = 1:length(app.xDataTraces{traceIndex});
            app.xPlotHandle.YData = app.xDataTraces{traceIndex};
            app.yPlotHandle.XData = 1:length(app.yDataTraces{traceIndex});
            app.yPlotHandle.YData = app.yDataTraces{traceIndex};

            for i = 1:length(app.regionTags{traceIndex})
                tag = app.regionTags{traceIndex}(i);
                typeIndex = find(matches(app.TypeListBox.Items, tag.type));
                app.plotRegion([tag.start_idx, tag.end_idx], typeIndex);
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

            app.UIFigure = uifigure;
            gridLayout = uigridlayout(app.UIFigure);
            app.GridMain = gridLayout;
            gridLayout.RowHeight = {22, '1x', 44};
            gridLayout.ColumnWidth = {150, '1x'};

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

            buttonGridLayout = uigridlayout(gridLayout, [1, 2]);
            buttonGridLayout.Layout.Row = 3;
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
            app.CrosshairLine.Visible = "off";

            % Keyboard shortcut menu
            app.Menu = uimenu('Parent', app.UIFigure, 'Label', 'Hot Keys');
            uimenu('Parent', app.Menu, 'Label', 'Zoom', 'Accelerator', 'z', 'Callback', @(src, evt) app.toggleZoom());
            uimenu('Parent', app.Menu, 'Label', 'Pan', 'Accelerator', 'g', 'Callback', @(src, evt) app.togglePan());
            uimenu('Parent', app.Menu, 'Label', 'Tag', 'Accelerator', 't', 'Callback', @(src, evt) app.toggleTagging());

            % Set callbacks
            app.UIAxes.ButtonDownFcn = @(src, evt) app.handleMousePress(src, evt);
            app.UIFigure.WindowKeyPressFcn = @(src, evt) app.handleKeyPress(src, evt);
            app.UIFigure.CloseRequestFcn = @(src, evt) app.handleClose(src, evt);
        end

        function tags = GetTags(app)
            tags = app.regionTags;
        end

        function Wait(app)
            waitfor(app.UIFigure)
        end
    end
end