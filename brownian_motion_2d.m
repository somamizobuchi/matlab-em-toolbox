function [x, y, t] = brownian_motion_2d(n, fs, D)
% BROWNIAN_MOTION_2D Generate 2D Brownian motion trace
%
% Inputs:
%   n  - Number of steps in the trace
%   fs - Sampling frequency (Hz)
%   D  - Diffusion constant (units: length^2/time)
%
% Outputs:
%   x - x-coordinates of the Brownian motion trace (nx1 vector)
%   y - y-coordinates of the Brownian motion trace (nx1 vector)
%   t - time vector (nx1 vector)
%
% The function generates a 2D Brownian motion trace using the relation:
% variance = 2*D*dt, where dt is the time step (1/fs)

% Validate inputs
if n <= 0 || ~isscalar(n) || mod(n,1) ~= 0
    error('n must be a positive integer');
end
if fs <= 0 || ~isscalar(fs)
    error('fs must be a positive scalar');
end
if D <= 0 || ~isscalar(D)
    error('D must be a positive scalar');
end

% Calculate time step
dt = 1/fs;

% Calculate standard deviation for each step
% For Brownian motion: <(x(t+dt) - x(t))^2> = 2*D*dt
sigma = sqrt(2*D*dt);

% Generate random increments
dx = sigma * randn(n-1, 1);
dy = sigma * randn(n-1, 1);

% Generate cumulative position (starting from origin)
x = [0; cumsum(dx)];
y = [0; cumsum(dy)];

% Generate time vector
t = (0:n-1)' / fs;

end