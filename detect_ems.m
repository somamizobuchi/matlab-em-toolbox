function [tags, options] = detect_ems(xy_deg, is_notrack, is_blink, fs, options)
% DETECT_EMS Detect eye movement events (saccades and drift) from eye position data
%
% Detects saccadic eye movements using velocity-based outlier detection with
% morphological filtering. Also identifies drift (smooth pursuit/fixation) periods.
% Returns all detected events in a structured table format.
%
% Inputs:
%   xy_deg      - [2 x N] matrix of eye position in degrees (x and y coordinates)
%   is_notrack  - [1 x N] logical vector indicating tracking loss
%   is_blink    - [1 x N] logical vector indicating blink periods
%   fs          - Sampling frequency in Hz (default: 1000)
%   options     - Name-value pairs:
%       'SGOrder'        - Savitzky-Golay filter order (default: 3)
%       'SGFrameLen'     - Savitzky-Golay frame length (default: 31)
%       'MorphWinSize'   - Morphological closing window size (default: 11)
%       'MinDuration'    - Minimum saccade duration in samples (default: 20)
%
% Outputs:
%   tags - Table with columns:
%       type      - Event type: "saccade" or "drift"
%       start_idx - Event start index
%       end_idx   - Event end index (inclusive)
%       info      - Struct containing event-specific metrics:
%                   For saccades: duration, peak_speed, angle, amplitude
%                   For drift: duration
%
% Example:
%   tags = detect_ems(xy_pos, notrack, blinks, 1000);
%   saccades = tags(tags.type == "saccade", :);
%   drift_periods = tags(tags.type == "drift", :);

arguments
    xy_deg (2,:) double
    is_notrack (1,:) logical
    is_blink (1,:) logical
    fs (1,1) double = 1000
    options.SGOrder (1,1) double = 3
    options.SGFrameLen (1,1) double = 31
    options.MorphWinSize (1,1) double = 7
    options.MinDuration (1,1) double = 20
    options.PlotResults (1,1) logical = false
end
    tags = table(strings(0), [], [], {}, 'VariableNames', ["type", "start_idx", "end_idx", "info"]);

    % Compute velocity using Savitzky-Golay filter (differentiation)
    vxy = sg_filter(xy_deg, options.SGOrder, options.SGFrameLen, 1, fs);
    
    % Calculate 2D speed (Euclidean norm of velocity)
    spd = vecnorm(vxy, 2, 1);
    
    % Mark invalid regions as NaN
    spd(is_notrack | is_blink) = nan;
    
    % Apply morphological closing to smooth speed profile
    % (dilation followed by erosion reduces noise while preserving peaks)
    spd_closed = movmin(movmax(spd, options.MorphWinSize, 2), options.MorphWinSize, 2);
    
    % Detect saccades as outliers in the closed speed signal
    % saccade_tf = isoutlier(spd_closed, "median");
    [~, pki, pkw] = findpeaks(spd_closed, "MinPeakHeight", 10);

    sacc_start = zeros(1,length(pki));
    sacc_end = zeros(1,length(pki));
    saccade_tf = false(1,size(spd, 2));
    for i = 1:length(pki)
        sacc_start(i) = max(1, pki(i) - round(pkw(i)/2));
        sacc_end(i) = min(length(spd), pki(i) + round(pkw(i)/2));
        saccade_tf(sacc_start(i):sacc_end(i)) = true;
    end

    if isempty(saccade_tf)
    end
    
    % Convert logical vectors to start/end indices
    % [sacc_start, sacc_end] = logical2bounds(saccade_tf);
    invalid_tf = is_blink | is_notrack;
    [invalid_start, invalid_end] = logical2bounds(invalid_tf);
    
    % Refine saccade boundaries and validate detections    
    for si = 1:length(sacc_start)
        start_idx = sacc_start(si);
        % Extend start boundary backward to local speed minimum
        if start_idx ~= 1
            while start_idx > 1 && (spd(start_idx) - spd(start_idx-1)) > 0
                start_idx = start_idx - 1;
            end
            sacc_start(si) = start_idx;
        end
        
        end_idx = sacc_end(si);
        % Extend end boundary forward to local speed minimum
        if end_idx ~= length(spd)
            while end_idx < length(spd) && (spd(end_idx+1) - spd(end_idx)) < 0
                end_idx = end_idx + 1;
            end
            sacc_end(si) = end_idx;
        end
        
        % Reject saccades below minimum duration threshold
        if (end_idx - start_idx) < options.MinDuration
            saccade_tf(start_idx:end_idx) = false;
            continue;
        end
        
        % Reject saccades overlapping with invalid regions (blinks/tracking loss)
        if any(start_idx <= invalid_end & invalid_start <= end_idx)
            invalid_tf(start_idx:end_idx) = true;
            continue;
        end
        
        % Mark refined saccade region
        saccade_tf(start_idx:end_idx) = true;

        % Add to info
        % Temporal properties
        info = struct();
        info.duration = (end_idx - start_idx + 1) / fs;
        info.peak_speed = max(spd(start_idx:end_idx));
    
        % Spatial properties
        info.angle = atan2d(...
            xy_deg(2, end_idx) - xy_deg(2, start_idx), ...
            xy_deg(1, end_idx) - xy_deg(1, start_idx) ...
            );
        info.amplitude = ...
            sqrt((xy_deg(1, end_idx) - xy_deg(1, start_idx))^2 + ...
            (xy_deg(2, end_idx) - xy_deg(2, start_idx))^2 );

        tmp = table("saccade", start_idx, end_idx, {info}, ...
            'VariableNames', ["type", "start_idx", "end_idx", "info"]);
        tags = cat(1, tags, tmp);
    end
    
    % Identify drift periods (non-saccade, non-invalid)
    [drift_start, drift_end] = logical2bounds(~saccade_tf & ~invalid_tf);
    for i = 1:length(drift_start)
        info = struct();
        info.duration = (drift_end(i) - drift_start(i) + 1) / fs;
        tmp = table("drift", drift_start(i), drift_end(i), {info}, ...
            'VariableNames', ["type", "start_idx", "end_idx", "info"]);
        tags = cat(1, tags, tmp);
    end
end


function [start_idcs, end_idcs] = logical2bounds(v)
% LOGICAL2BOUNDS Convert logical vector to start/end index pairs
%
% Finds contiguous regions of true values in a logical vector and returns
% their start and end indices.
%
% Inputs:
%   v - [1 x N] or [N x 1] logical vector
%
% Outputs:
%   start_idcs - Indices where true regions begin
%   end_idcs   - Indices where true regions end (inclusive)

arguments
    v logical {mustBeVector}
end

    % Find rising and falling edges
    edges = diff([false v]);
    start_idcs = find(edges == 1);
    end_idcs = find(edges == -1) - 1;  % Subtract 1 to get last true index
    
    % Handle case where vector ends with true (no falling edge)
    if length(start_idcs) > length(end_idcs)
        end_idcs(end+1) = length(v);
    end
end