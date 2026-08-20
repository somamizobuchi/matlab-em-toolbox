function out = get_segments(xy, T, event)
arguments
    xy double
    T table
    event (1,1) string = ""
end

if strlength(event) > 0
    T = T(T.event == event, :);
end

out = cell(height(T), 1);
for i = 1:height(T)
    out{i} = xy(:, T.start_idx(i):T.end_idx(i));
end

end