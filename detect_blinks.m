function blinks = detect_blinks(pos_deg, fs, pad_ends, threshold, hpf_fc_hz)
arguments
    pos_deg (2,:) double
    fs (1,1) double {mustBePositive}
    pad_ends (1,1) double {mustBeInteger, mustBePositive} = 0
    threshold (1,1) double {mustBePositive} = 300
    hpf_fc_hz (1,1) double {mustBePositive} = 100
end

v = sgfilter(pos_deg, fs, 3, 11, 1);
[b, a] = butter(3, hpf_fc_hz/(fs/2), "high");
v_filt = filtfilt(b, a, v')';

blink_tf = any(v_filt.^2 > threshold.^2, 1);
blink_tf = logical(movmin(movmax(blink_tf, 80, 2), 80, 2));

blinks_start = find(diff([false blink_tf]) == 1);
blinks_end = find(diff([false blink_tf]) == -1);
if length(blinks_end) < length(blinks_start)
    blinks_end(end+1) = length(blink_tf);
end

% Pad blinks
blinks_start = max(1, blinks_start - pad_ends);
blinks_end = min(length(blink_tf), blinks_end + pad_ends);

% Format to event table
blinks = table( ...
    blinks_start', ...
    blinks_end', ...
    repelem("blink", length(blinks_start), 1), ...
    repelem({struct()}, length(blinks_start), 1), ...
    'VariableNames', ["start_idx", "end_idx", "event", "info"]);
end