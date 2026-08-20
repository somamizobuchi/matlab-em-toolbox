function [tags, v_filt, options] = detect_saccades(xy, fs, ignore_tf, options)
%DETECT_SACCADES Detect saccadic eye movements from eye tracking data.
%   This function identifies saccades in eye movement recordings by analyzing
%   velocity signals and applies multiple filtering criteria to distinguish
%   true saccades from noise and microsaccades.
%
%   SYNTAX
%       tags = detect_saccades(xy, fs)
%       tags = detect_saccades(xy, fs, ignore_tf)
%       tags = detect_saccades(xy, fs, ignore_tf, options)
%
%   INPUTS
%       xy              - 2-by-N array of eye position (x, y coordinates in pixels or degrees)
%       fs              - Sampling frequency in Hz (must be positive)
%       ignore_tf       - Logical array indicating time points to ignore (default: all false)
%       options         - Name-value arguments structure:
%           sg_order    - Savitzky-Golay filter order (default: 3)
%           sg_frame_len - Savitzky-Golay filter frame length (default: 31)
%           win_size    - Window size for morphological filtering (default: 5)
%           min_speed - Velocity threshold to identify saccade regions (default: 1.25 deg/s)
%           min_peak_speed - Minimum peak velocity threshold (default: 5 deg/s)
%           min_duration - Minimum saccade duration in seconds (default: 0.015 s)
%
%   OUTPUT
%       tags            - Table with one row per detected saccade. Columns:
%           type        - String identifier ("saccade")
%           start_idx   - Start index in original eye position array
%           end_idx     - End index in original eye position array
%           info        - Structure containing saccade properties:
%               .duration - Duration in seconds
%               .peak_speed - Maximum velocity during saccade
%               .angle - Direction angle in degrees
%               .amplitude - Spatial distance in pixels/degrees
%               .velocity - 2-by-N velocity trace during saccade

arguments
    xy (2, :) double
    fs (1, 1) double {mustBePositive}
    ignore_tf logical = zeros(1, size(xy, 2))
    options.sg_order (1, 1) double {mustBePositive} = 3
    options.sg_frame_len (1, 1) double {mustBePositive} = 31
    options.win_size (1, 1) double {mustBePositive} = 5
    options.min_speed (1, 1) double {mustBePositive} = 1.25
    options.min_peak_speed (1, 1) double {mustBePositive} = 5
    options.min_duration (1, 1) double {mustBePositive} = 0.015
end

% Compute velocity by applying Savitzky-Golay filter to position data
v_filt = sg_filter(xy, options.sg_order, options.sg_frame_len, 1, fs);

% Calculate speed magnitude from 2D velocity vectors
spd = vecnorm(v_filt, 2, 1);

% Apply morphological filtering (dilate then erode) to fill small gaps and remove noise
spd_closed = movmin(movmax(spd, options.win_size), options.win_size);

% Identify samples where speed exceeds the saccade threshold
is_saccade = (spd_closed > options.min_speed) & ~ignore_tf;

% Detect transitions (0→1 = start, 1→0 = end)
s_edges = diff([false is_saccade]);
s_start = find(s_edges == 1);
s_end = find(s_edges == -1);

% Handle edge case: if signal ends during a saccade, extend end index
if length(s_start) > length(s_end)
    s_end(end+1) = length(is_saccade);
end

% Exit early if no saccade candidates detected
if isempty(s_start) || isempty(s_end)
    warning('No saccades detected.');
    tags = table();
    return;
end

% Detect invalid regions
invalid_edges = diff([false ignore_tf]);
invalid_start = find(invalid_edges == 1);
invalid_end = find(invalid_edges == -1);
if length(invalid_start) > length(invalid_end)
    invalid_end(end+1) = length(is_saccade);
end


% Calculate saccade duration and adaptive peak speed threshold
dur = ((s_end - s_start) + 1) ./ fs;
peak_speed_thresh = max(options.min_peak_speed, dur * 150);

% Validate saccades: must meet minimum duration and peak speed criteria
valid = true(1,length(s_start));
for i = 1:length(s_start)
    % Reject if duration is below minimum threshold
    if dur(i) < options.min_duration
        valid(i) = false;
        continue;
    end

    % Refect if overlapping with invalid region
    if any(s_start(i) <= invalid_end & invalid_start <= s_end(i))
        valid(i) = false;
        continue;
    end

    % Reject if peak speed does not meet adaptive threshold
    if (max(spd(s_start(i):s_end(i)))) < peak_speed_thresh(i)
        valid(i) = false;
    end
end

% Keep only valid saccades
s_start = s_start(valid);
s_end = s_end(valid);

% Populate output table with saccade properties
type = strings(length(s_start), 1);
start_idx = zeros(length(s_start), 1);
end_idx = zeros(length(s_start), 1);
info = cell(length(s_start), 1);

for i = 1:length(s_start)
    type(i) = "saccade";
    start_idx(i) = s_start(i);
    end_idx(i) = s_end(i);

    % Temporal properties
    info{i}.duration = (s_end(i) - s_start(i) + 1) / fs;
    info{i}.peak_speed = max(spd(s_start(i):s_end(i)));

    % Spatial properties
    info{i}.angle = atan2d(...
        xy(2, s_end(i)) - xy(2, s_start(i)), ...
        xy(1, s_end(i)) - xy(1, s_start(i)) ...
        );
    info{i}.amplitude = ...
        sqrt( (xy(1, s_end(i)) - xy(1, s_start(i)))^2 + ...
        (xy(2, s_end(i)) - xy(2, s_start(i)))^2 );

    % Store velocity trace during saccade
    info{i}.velocity = v_filt(:, s_start(i):s_end(i));
end

tags = table(type, start_idx, end_idx, info);

end