function [em, is_saccade, is_drift] = detect_ems(xy_deg, fs, ignore_tf, options)
% DETECT_EMS  Detect and classify eye movements in a gaze position trace.
%
%   [em, is_saccade, is_drift] = DETECT_EMS(xy_deg, fs, ignore_tf)
%   [em, is_saccade, is_drift] = DETECT_EMS(xy_deg, fs, ignore_tf, Name=Value)
%
%   Classifies each sample in a binocular gaze trace into one of four
%   mutually exclusive categories: blink, saccade, drift, or ignored.
%   Saccade onset and offset are located by walking outward from each
%   speed peak until the sign of acceleration reverses. Drift segments
%   are the residual intervals that are neither blinks, saccades, nor
%   ignored samples.
%
% Inputs:
%   xy_deg    - (2 x N) gaze position in degrees of visual angle.
%                Row 1 = horizontal (x), Row 2 = vertical (y).
%                NaN values are treated as missing and linearly interpolated
%                before processing.
%   fs        - Scalar sample rate in Hz.
%   ignore_tf - (1 x N) logical mask. True samples are excluded from
%                saccade and drift detection (e.g. stimulus off, tracking
%                loss). Blink samples are added to this mask internally.
%
% Outputs:
%   em        - Table of detected eye-movement events, sorted by start
%                time, with columns:
%                  start_idx  - Sample index of event onset.
%                  end_idx    - Sample index of event offset.
%                  event      - Event type: "blink" | "saccade" | "drift".
%                  info       - Cell array containing a struct of
%                               event-specific statistics (see below).
%               Saccade info fields:  amplitude (deg), angle (rad),
%                                     peak_speed (deg/s).
%               Drift info fields:    duration (s), span (deg),
%                                     curvature (1/deg, mean Menger).
%   is_saccade - (1 x N) logical mask, true during detected saccades.
%   is_drift   - (1 x N) logical mask, true during detected drift periods.
%
% Options (Name=Value pairs):
%   lpf_fc                - Low-pass cutoff frequency (Hz) applied to the
%                           speed signal before peak detection. Default: 30.
%   blink_threshold       - Pupil-size threshold passed to DETECT_BLINKS.
%                           Default: 25.
%   saccade_min_prominence - Minimum speed-peak prominence (deg/s) required
%                           to classify a peak as a saccade. Default: 10.
%   saccade_max_width     - Maximum speed-peak width (samples) for saccade
%                           detection. Default: 50.
%   sg_pos_order / sg_pos_window  - Savitzky-Golay polynomial order and
%                           window for position smoothing. Default: 3 / 11.
%   sg_vel_order / sg_vel_window  - Savitzky-Golay polynomial order and
%                           window for velocity (1st derivative).
%                           Default: 2 / 7.
%   sg_acc_order / sg_acc_window  - Savitzky-Golay polynomial order and
%                           window for acceleration used to find saccade
%                           endpoints. Default: 3 / 11.
%   curvature_rate        - Target rate (Hz) at which drift curvature is
%                           computed; the signal is downsampled by stride =
%                           round(fs / curvature_rate). Default: 50.
%
% Example:
%   ignore = false(1, size(xy, 2));
%   [em, is_sac, is_dft] = detect_ems(xy, 1000, ignore, ...
%       saccade_min_prominence=15, lpf_fc=40);
%
% See also: DETECT_BLINKS, SGFILTER
arguments
    xy_deg      (2,:) double
    fs          (1,1) double    {mustBePositive}
    ignore_tf   (1,:) logical = false(1,size(xy_deg, 2))
    % Speed low-pass filter
    options.lpf_fc              (1,1) double {mustBePositive} = 30    % Cutoff frequency (Hz) for speed smoothing
    % Blink detection
    options.blink_threshold     (1,1) double {mustBePositive} = 25    % Threshold for blink detection
    % Saccade peak detection
    options.saccade_min_prominence (1,1) double {mustBePositive} = 10 % Minimum peak prominence (deg/s) to count as a saccade
    options.saccade_max_width   (1,1) double {mustBePositive} = 50    % Maximum peak width (samples) for saccade detection
    % Savitzky-Golay filter settings
    options.sg_pos_order        (1,1) double {mustBePositive} = 3     % Polynomial order for position SG filter
    options.sg_pos_window       (1,1) double {mustBePositive} = 11    % Window length for position SG filter (samples, must be odd)
    options.sg_vel_order        (1,1) double {mustBePositive} = 2     % Polynomial order for velocity SG filter
    options.sg_vel_window       (1,1) double {mustBePositive} = 7     % Window length for velocity SG filter (samples, must be odd)
    options.sg_acc_order        (1,1) double {mustBePositive} = 3     % Polynomial order for acceleration SG filter
    options.sg_acc_window       (1,1) double {mustBePositive} = 11    % Window length for acceleration SG filter (samples, must be odd)
    % Drift curvature
    options.curvature_rate      (1,1) double {mustBePositive} = 50    % Target sample rate (Hz) for curvature computation
end

% Interpolate missing
% fillmissing only treats NaN as missing, so Inf/-Inf must be converted
% to NaN first or they pass through untouched and reach filtfilt later.
xy_deg(~isfinite(xy_deg)) = nan;
pos = fillmissing(xy_deg, "linear", 2);

% Detect blinks
blinks = detect_blinks(pos, fs, options.blink_threshold);
is_blink = false(1, size(pos, 2));
% Replace + interpolate blinks
if ~isempty(blinks)
    for i = 1:height(blinks)
        ignore_tf(blinks.start_idx(i):blinks.end_idx(i)) = true;
        is_blink(blinks.start_idx(i):blinks.end_idx(i)) = true;
        pos(:, blinks.start_idx(i):blinks.end_idx(i)) = nan;
    end
    pos = fillmissing(pos, "linear", 2);
end

% If blinks cover the entire trace, there are no finite samples left to
% interpolate from, and fillmissing leaves pos all-NaN. Bail out here
% with a single whole-trial blink event instead of feeding non-finite
% data into sgfilter/filtfilt downstream.
if ~all(isfinite(pos(:)))
    is_saccade = false(1, size(pos, 2));
    is_drift   = false(1, size(pos, 2));
    em = table( ...
        1, size(pos, 2), "blink", {struct()}, ...
        'VariableNames', ["start_idx", "end_idx", "event", "info"]);
    return;
end

% Position filtered
xy = sgfilter(pos, fs, options.sg_pos_order, options.sg_pos_window, 0);

% Speed calculation
v = sgfilter(pos, fs, options.sg_vel_order, options.sg_vel_window, 1);
s = vecnorm(v, 2, 1);
[b, a] = butter(2, options.lpf_fc/(fs/2), "low");
s_filt = filtfilt(b, a, s);

% Find peaks
[~, locs] = findpeaks(s_filt, ...
    'MinPeakProminence', options.saccade_min_prominence, ...
    'MaxPeakWidth', options.saccade_max_width);

% Find endpoints based on acceleration
acc = sgfilter(s_filt, fs, options.sg_acc_order, options.sg_acc_window, 1);
saccades = [];
is_saccade = false(1, size(pos, 2));
for si = 1:length(locs)
    saccade = struct();
    saccade.event = "saccade";
    peak_idx = locs(si);
    valid = true;

    ii = 1;
    while true
        if (peak_idx - ii) <= 1; break; end
        if ignore_tf(peak_idx - ii)
            valid = false;
            break;
        end
        if acc(peak_idx - ii) <= 0
            break;
        end
        ii = ii + 1;
    end
    if ~valid
        continue;
    end
    saccade.start_idx = peak_idx - ii + 1;

    ii = 1;
    while true
        if (peak_idx + ii) >= length(s_filt); break; end
        if ignore_tf(peak_idx + ii)
            valid = false;
            break;
        end
        if acc(peak_idx + ii) >= 0
            break;
        end
        ii = ii + 1;
    end
    if ~valid
        continue;
    end
    saccade.end_idx = peak_idx + ii - 1;

    % Calculate saccade related stats
    info = struct();
    vec = diff(xy(:,[saccade.start_idx, saccade.end_idx]), [], 2);
    info.amplitude = vecnorm(vec);
    info.angle = atan2(vec(2), vec(1));
    info.peak_speed = s(peak_idx);

    saccade.info = {info};
    saccades = [saccades saccade];

    is_saccade(saccade.start_idx:saccade.end_idx) = true;
end
if isempty(saccades)
    saccades = table('Size', [0 4], ...
        'VariableTypes', {'double', 'double', 'string', 'cell'}, ...
        'VariableNames', {'start_idx', 'end_idx', 'event', 'info'});
else
    saccades = struct2table(saccades);
end

% Drift
is_drift = ~is_blink & ~is_saccade & ~ignore_tf;
drift_start = find(diff([false, is_drift]) == 1);
drift_end = find(diff([false, is_drift]) == -1)-1;
if length(drift_start) > length(drift_end)
    drift_end(end+1) = size(pos, 2);
end

drift_info = [];
for i = 1:length(drift_start)
    info = struct();
    info.duration = (drift_end(i) - drift_start(i) + 1) ./ fs;
    % add other info
    xy_seg = xy(:, drift_start(i):drift_end(i));
    info.span = max(pdist(xy_seg')); % max distance between pairs

    if isempty(info.span)
        info.span = nan;
    end

    N = size(xy_seg, 2);
    % Use every nth sample to compute curvature at a meaningful spatial scale
    stride = max(1, round(fs / options.curvature_rate)); % downsample to ~curvature_rate Hz for curvature

    idx = 1:stride:N;
    xy_ds = xy_seg(:, idx);
    N_ds  = size(xy_ds, 2);
    curv  = nan(N_ds, 1);

    for k = 2:N_ds-1
        x1 = xy_ds(1,k-1); y1 = xy_ds(2,k-1);
        x2 = xy_ds(1,k);   y2 = xy_ds(2,k);
        x3 = xy_ds(1,k+1); y3 = xy_ds(2,k+1);

        a = hypot(x2-x1, y2-y1);
        b = hypot(x3-x2, y3-y2);
        c = hypot(x3-x1, y3-y1);

        s_tri   = (a + b + c) / 2;
        area_sq = s_tri*(s_tri-a)*(s_tri-b)*(s_tri-c);

        if area_sq > 0 && a*b*c > 0
            curv(k) = 4 * sqrt(area_sq) / (a * b * c);
        end
    end

    info.curvature = mean(curv, 'omitnan');

    % Remove extreme outliers if desired (similar to your 300 threshold)
    curv = abs(curv);
    info.curvature = mean(curv, 'omitnan');
    %------
    drift_info = [drift_info; {info}];
end

drifts = table( ...
    drift_start', ...
    drift_end', ...
    repelem("drift", length(drift_start), 1), ...
    drift_info, ...
    'VariableNames', ["start_idx", "end_idx", "event", "info"]);


em = [blinks; saccades; drifts];
end