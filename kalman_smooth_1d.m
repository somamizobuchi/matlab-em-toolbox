function [pos_smooth, vel_smooth] = kalman_smooth_1d(xy, dt, R, sigma_a)

% xy        : 1×N position trace (degrees)
% dt        : sampling interval (e.g., 0.001 for 1 kHz)
% R         : measurement noise variance
% sigma_a   : assumed acceleration std (deg/s^2)

N = length(xy);

% State: [position; velocity]
F = [1 dt;
     0  1];

H = [1 0];

Q = sigma_a^2 * [dt^4/4 dt^3/2;
                 dt^3/2 dt^2];

I = eye(2);

% Allocate storage
x_pred = zeros(2,N);
P_pred = zeros(2,2,N);

x_filt = zeros(2,N);
P_filt = zeros(2,2,N);

% Initial state
x = [xy(1); 0];
P = eye(2);

%% ----- FORWARD KALMAN FILTER -----

for k = 1:N
    
    % Predict
    x = F*x;
    P = F*P*F' + Q;
    
    x_pred(:,k) = x;
    P_pred(:,:,k) = P;
    
    % Update
    z = xy(k);
    K = P*H'/(H*P*H' + R);
    x = x + K*(z - H*x);
    
    % Joseph form (stable)
    P = (I - K*H)*P*(I - K*H)' + K*R*K';
    
    x_filt(:,k) = x;
    P_filt(:,:,k) = P;
end

%% ----- RTS SMOOTHER (BACKWARD PASS) -----

x_smooth = x_filt;
P_smooth = P_filt;

for k = N-1:-1:1
    
    C = P_filt(:,:,k)*F'/P_pred(:,:,k+1);
    
    x_smooth(:,k) = x_filt(:,k) + ...
        C*(x_smooth(:,k+1) - x_pred(:,k+1));
    
    P_smooth(:,:,k) = P_filt(:,:,k) + ...
        C*(P_smooth(:,:,k+1) - P_pred(:,:,k+1))*C';
end

pos_smooth = x_smooth(1,:);
vel_smooth = x_smooth(2,:);
end