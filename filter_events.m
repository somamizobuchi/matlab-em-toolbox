function evts = filter_events(T, event)
% FILTER_EVENTS  Filter eye movement table by event type.
%
%   evts = FILTER_EVENTS(T, event) returns rows of T matching the given
%   event type, with the info struct expanded into separate columns.
%
%   Inputs:
%     T      - Eye movement table returned by detect_ems
%     event  - Event type to filter: "saccade", "drift", or "blink"
%
%   Output:
%     evts   - Table with columns: start_idx, end_idx, and all fields
%              from the event-specific info struct
%
%   Example:
%     saccades = filter_events(ems, "saccade");
arguments
    T table
    event (1,1) string {mustBeTextScalar}
end


these_evts = T.event == event;
if ~any(these_evts)
    warning("No events detected for: %s", event);
    evts = table();
    return;
end

info = [T.info{these_evts}];
info = struct2table(info);
evts = [T(these_evts, ["start_idx", "end_idx"]), info];

end