function w = hann2(N)
    [X, Y] = meshgrid(linspace(-1, 1, N), linspace(-1, 1, N));
    r = sqrt(X.^2 + Y.^2);
    r = min(r, 1);  % clamp radius to [0, 1]
    w = 0.5 * (1 + cos(pi * r));  % Hann window as function of radius
end
