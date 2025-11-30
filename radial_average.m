function [out, r, n] = radial_average(x, n_bins)
arguments
    x double {mustBeMatrix}
    n_bins (1,1) {mustBePositive, mustBeInteger}
end
    sz = size(x);
    if mod(sz(1), 2) == 0
        xv = -sz(2)/2:sz(2)/2-1;
        yv = -sz(1)/2:sz(1)/2-1;
    else
        xv = -(sz(2)-1)/2:(sz(2)-1)/2;
        yv = -(sz(1)-1)/2:(sz(1)-1)/2;
    end
    rr = sqrt(xv.^2 + yv'.^2);
    rv = [0 linspace(eps, max(rr(:)), n_bins)];
    ind = discretize(rr(:), rv);

    r = [0 movmean(rv(1,2:end), 2, 2, 'Endpoints','discard')];
    out = accumarray(ind, x(:), [n_bins, 1], @mean);
    n = groupcounts(ind(:));
end