% Load test dataset
data = load("test_data.mat");
app = EMTagApp(data.xy);
app.Wait();
% GetTags returns an event table in detect_ems' schema
events = app.GetTags();
clear app;
%%
% Plot events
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
