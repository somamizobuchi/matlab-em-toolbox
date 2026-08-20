function out = pair_tags(tags1, tags2, min_samples, min_proportion, output)
arguments
    tags1 table
    tags2 table
    min_samples (1,1) double {mustBeInteger, mustBePositive} = 5
    min_proportion (1,1) double {mustBeInRange(min_proportion, 0, 1)} = 0.9
    output (1,1) string {mustBeMember(output, ["union", "intersection", "shorter", "longer"])} = "union"
end
    t1 = [tags1.start_idx, tags1.end_idx];
    t2 = [tags2.start_idx, tags2.end_idx];
    % Compute longer of all paired intervals
    l_total = max(t1(:,2), t2(:,2)')- min(t1(:,1), t2(:,1)') + 1;
    l_overlap = max(0, min(t1(:,2), t2(:,2)') - max(t1(:,1), t2(:,1)') + 1);

    keep_tf = l_overlap > min_samples & (l_overlap ./ l_total) > min_proportion;
    
    [t1_idcs, t2_idcs] = find(keep_tf);
    if isempty(t1_idcs)
        out = [];
        return;
    end
    
    out = zeros(length(t1_idcs), 2);
    for i = 1:length(t1_idcs)
        switch output
            case "union"
                out(i, 1) = min(t1(t1_idcs(i), 1), t2(t2_idcs(i), 1));
                out(i, 2) = max(t1(t1_idcs(i), 2), t2(t2_idcs(i), 2));
                continue;
            case "intersection"
                out(i, 1) = max(t1(t1_idcs(i), 1), t2(t2_idcs(i), 1));
                out(i, 2) = min(t1(t1_idcs(i), 2), t2(t2_idcs(i), 2));
                continue;
            case "shorter"
                use_t1 = peak2peak(t1(t1_idcs(i),:)) < peak2peak(t2(t2_idcs(i),:));
            case "longer"
                use_t1 = peak2peak(t1(t1_idcs(i),:)) > peak2peak(t2(t2_idcs(i),:));
        end

        if use_t1
            out(i,:) = t1(t1_idcs(i),:);
        else
            out(i,:) = t2(t2_idcs(i),:);
        end
    end

    out = unique(out, "rows");
end