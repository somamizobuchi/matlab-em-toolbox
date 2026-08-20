% Load sample data
data = load("./test_data.mat");
% data.ignore_tf = eis_data.eye_data.eye_1.blinks | eis_data.eye_data.eye_1.no_track; 
% Detect eye movements
ems = detect_ems(data.xy, data.fs, data.ignore_tf);
% ems is a table with one row per detected eye movement event:
%
%   Column    | Type   | Description
%   ----------+--------+----------------------------------------------
%   start_idx | double | Sample index where the event begins
%   end_idx   | double | Sample index where the event ends
%   event     | string | Event type: "saccade", "drift", or "blink"
%   info      | cell   | Struct with event-specific stats
%% Plot events
events = unique(ems.event);
colors = hsv(length(events));

figure;
hold on;
h_xy = plot(data.xy', '.-');
h_xy(1).DisplayName = "X";
h_xy(2).DisplayName = "Y";

for i = 1:length(events)
    this_evt = ems.event == events(i);
    h = xregion(ems.start_idx(this_evt), ...
        ems.end_idx(this_evt), ...
        "FaceColor", colors(i,:), ...
        "HandleVisibility", "off");
    h(1).HandleVisibility = "on";
    h(1).DisplayName = events(i);
    info = [ems.info{this_evt}];

    % Show amplitude for saccades
    if ems.event(this_evt) == "saccade"
        lines = xline(ems.start_idx(this_evt), "HandleVisibility", "off");
        for si = 1:length(info)
            lines(si).Label = sprintf("Amplitude: %.2f", info(si).amplitude);
        end
    end
end
legend();
xlabel("Samples");
%% Example using `filter_events`
% `filter_events` will filter the ems table for specified event and additionally flatten the `info` field
saccades    = filter_events(ems, "saccade");
drifts      = filter_events(ems, "drift");
% Now we can access saccade related events directly. (e.g. saccade.amplitude, saccade.peak_speed, ...)
figure;
tiledlayout("horizontal");

nexttile;
histogram(saccades.amplitude, 10);
xlabel("Saccade amplitude (\circ)");

nexttile;
histogram(drifts.duration, 10);
xlabel("Drift duration (s)");
%% Example using `get_segments`
segments = get_segments(data.xy, ems, "drift");

figure;
hold on;
for i = 1:length(segments)
    plot(segments{i}' - segments{i}(:,1)', '.-');
end
xlabel("Samples");
