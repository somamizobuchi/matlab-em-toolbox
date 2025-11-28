function [D, Dtensor, R, tau, S, bias, stats] = calculate_diffusion_constant(x, y, fs, max_lag, varargin)
% calculate_diffusion_constant computes the diffusion constant and related metrics
% for given trajectories in x and y.
%
% Syntax:
%   [D, Dtensor, R, tau, S, stats] = calculate_diffusion_constant(x, y, fs, max_lag, varargin)
%
% Inputs:
%   x       - (1,:) cell array of x-coordinates, where each cell contains a vector of positions.
%   y       - (1,:) cell array of y-coordinates, where each cell contains a vector of positions.
%   fs      - Sampling frequency (Hz), must be a positive scalar.
%   max_lag - Maximum lag time for analysis, must be a positive integer.
%   varargin - Optional name-value pairs:
%       'method'      - Method for diffusion calculation, either 'msd' (mean squared displacement) or 'var' (variance).
%       'removeBias'  - Logical flag to indicate whether to remove bias from the data (default is false).
%
% Outputs:
%   D       - Estimated diffusion constant.
%   Dtensor  - Diffusion tensor matrix.
%   R       - Error sigma matrix
%   tau     - Time lags corresponding to the analysis.
%   S       - Variance/MSD used to fit lines.
%   stats   - Structure containing standard errors and mean squared errors of the estimates.
%
% Example:
%   [D, Dtensor, R, tau, S, stats] = calculate_diffusion_constant(x, y, fs, max_lag, 'method', 'msd');
%
% Notes:
%   - The function checks that the input trajectories are of the same length and shape.
%   - The function can handle multiple trajectories provided in cell arrays.
%   - The output diffusion constant can be used to characterize the mobility of particles in the given trajectories.

arguments
    x (1,:) {iscell}
    y (1,:) {iscell}
    fs (1,1) double {mustBePositive}
    max_lag (1,1) double {mustBePositive mustBeInteger}
end
arguments (Repeating)
    varargin
end

expectedMethods = {'msd', 'var'};
defaultMethod = 'msd';

p = inputParser;
addParameter(p, 'method', defaultMethod, @(x) any(validatestring(x,expectedMethods)));
addParameter(p, 'removeBias', true, @islogical);
parse(p, varargin{:});

% Check inputs are correct shape
if ~all(cellfun(@(x,y) all(size(x) == size(y)) && isvector(x) && isvector(y), x, y))
    error("x and y should be (1,:) cell arrays with the same number of elements in x{i} and y{i}");
end

x = cellfun(@(x) x(:)', x, 'UniformOutput', false);
y = cellfun(@(x) x(:)', y, 'UniformOutput', false);

% Check max_lags are less than minimum trace length
if any(cellfun(@length, x) <= max_lag)
    error("max_lag must be less than the minimum trace length");
end

if p.Results.removeBias
    bias_x = cellfun(@(x) mean(diff(x)), x);
    bias_y = cellfun(@(x) mean(diff(x)), y);
    bias = [bias_x; bias_y];
end

tau = (1:max_lag) / fs;

if p.Results.method == "msd"
    msd_x = zeros(1,length(max_lag));
    msd_y = zeros(1,length(max_lag));
    msd_xy = zeros(1,length(max_lag));
elseif p.Results.method == "var"
    cov_mats = zeros(2,2,length(max_lag));
end

S = zeros(2,2,max_lag);

for lag = 1:max_lag
    dx = [];
    dy = [];
    for i = 1:length(x)
        dx_tmp = x{i}(1:end-lag) - x{i}(lag+1:end);
        dy_tmp = y{i}(1:end-lag) - y{i}(lag+1:end);

        if p.Results.removeBias
            dx_tmp = dx_tmp - bias_x(i) * tau(lag);
            dy_tmp = dy_tmp - bias_y(i) * tau(lag);
        end
        
        dx = [dx dx_tmp];
        dy = [dy dy_tmp];
    end

    if p.Results.method == "msd"
        S(1,1,lag) = mean(dx.^2);
        S(2,2,lag) = mean(dy.^2);
        S(1,2,lag) = mean(dx.^2 + dy.^2);
    elseif p.Results.method == "var"
        S(:,:,lag) = cov(dx, dy);
    end
end

X = [tau(:), ones(length(tau), 1)]; % Design matrix
w = 1 ./ tau(:);    % for weighted least squares

[coeffs, ses, mses] = lscov(X, reshape(S, [], max_lag)', w);
coeffs = reshape(coeffs', 2,2, []);
stats.ses = reshape(ses', 2,2, []);
stats.mses = reshape(mses', 2,2, []);

if p.Results.method == "msd"
    Dtensor = [squeeze(coeffs(1,1,1))/2 0; 0 squeeze(coeffs(2,2,1))/2];
    R = coeffs(:,:,2) / [2 4; 4 2];
    D = squeeze(coeffs(1,2,1)) / 4;
    stats.mse = mses;
elseif p.Results.method == "var"
    Dtensor = coeffs(:,:,1) / 2;
    R = coeffs(:,:,2) / 2;
    D = mean(eig(Dtensor));
end

end