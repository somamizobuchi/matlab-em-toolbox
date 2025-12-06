function plot_diffusion_ellipse(ax, D, time_scale, varargin)
    % PLOT_DIFFUSION_ELLIPSE Plot ellipse representing a 2D diffusion tensor
    %
    % Inputs:
    %   D     - 2x2 diffusion tensor in units^2/sec
    %   scale - Scaling factor (use 1 for standard ellipse)
    
    arguments
        ax (1,1) matlab.graphics.axis.Axes
        D (2,2) double {mustBeReal, mustBeFinite}
        time_scale (1,1) double {mustBePositive, mustBeFinite}
    end
    arguments (Repeating)
        varargin
    end
    
    % Validate symmetry
    if ~issymmetric(D)
        warning('Diffusion tensor D is not symmetric. Symmetrizing...');
        D = (D + D') / 2;
    end
    
    % Eigendecomposition and sorting
    [V, Lambda] = eig(D);
    [lambda, idx] = sort(diag(Lambda), 'descend');
    V = V(:, idx);
    Lambda = diag(lambda);
    
    % Create unit circle
    theta = linspace(0, 2*pi, 100);
    circle = [cos(theta); sin(theta)];
    
    % Transform to ellipse
    % sqrt(D × t) gives spatial spread in arcmin
    ellipse = V * sqrt(time_scale * Lambda) * circle;
    
    plot(ax, ellipse(1,:), ellipse(2,:), varargin{:});
end