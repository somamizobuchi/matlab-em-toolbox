% TEST_DETECT_AND_TAG  Detect eye movements, then manually review/correct.
%
% Streamlined tagging workflow:
%   1. Run detect_ems on a gaze trace to get auto-detected events.
%   2. Pass the trace and events straight into EMTagApp to review/correct.
%   3. Read the corrected events back out after the app is closed.
%
% EMTagApp takes the same (2 x N) trace as detect_ems and consumes/returns
% events in detect_ems' table schema, so no conversion is needed.

% Load sample data
data = load("./test_data.mat");

% Detect eye movements automatically
ems = detect_ems(data.xy, data.fs, data.ignore_tf);

% Launch the tagging app pre-populated with the detections.
app = EMTagApp(data.xy, ems);
app.Wait();

% Retrieve the (possibly edited) events after the app is closed
events = app.GetTags();
clear app;

%% Plot the corrected events
types = unique(events.event);
colors = hsv(length(types));

figure;
hold on;
h_xy = plot(data.xy', '.-');
h_xy(1).DisplayName = "X";
h_xy(2).DisplayName = "Y";

for i = 1:length(types)
    this_evt = events.event == types(i);
    h = xregion( ...
        events.start_idx(this_evt), ...
        events.end_idx(this_evt), ...
        "FaceColor", colors(i,:), ...
        "HandleVisibility", "off");
    h(1).HandleVisibility = "on";
    h(1).DisplayName = types(i);
end
legend();
title("Manually corrected eye-movement tags");
