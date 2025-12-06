function tf = isbetweenAngle(theta, low, high)
%ISBETWEENANGLE True if angle(s) are between two bounds, with wrap handling.
%
%   TF = ISBETWEENANGLE(THETA, LOW, HIGH)
%   behaves like ISBETWEEN but for circular angles. Angles may be any real
%   number. Boundaries LOW and HIGH are inclusive.
%
%   Example:
%       isbetweenAngle(4*pi, -pi, pi)   % returns true

    % Wrap everything to [-pi, pi)
    theta = wrapToPi(theta);
    low   = wrapToPi(low);
    high  = wrapToPi(high);

    % Case 1: normal interval (no wrap)
    if low <= high
        tf = (theta >= low) & (theta <= high);
    else
        % Case 2: wrapped interval
        % Example: low = 3 rad, high = -2 rad
        % Means range is [low..pi] U [-pi..high]
        tf = (theta >= low) | (theta <= high);
    end
end
