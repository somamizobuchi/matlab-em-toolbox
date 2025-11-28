function out = sg_filter(x, order, framelen, p, fs)
arguments
    x double {mustBeMatrix}
    order (1,1) {mustBePositive, mustBeInteger}
    framelen (1,1) {mustBePositive, mustBeInteger}
    p (1,1) double {mustBeInteger, mustBeGreaterThanOrEqual(p, 0)} = 0
    fs (1,1) double {mustBePositive} = 1000;
end
[b, g] = sgolay(order,framelen);
if p == 0
    ycenter = convn(x, b((framelen+1)/2,:), 'valid');
    ybegin = b(end:-1:(framelen+3)/2,:) * x(:,framelen:-1:1)';
    yend = b((framelen-1)/2:-1:1,:) * x(:,end:-1:end-(framelen-1))';
    out = [ybegin', ycenter, yend'];
else
    half_win = (framelen - 1) / 2;
    x_padded = padarray(x, [0, half_win], "replicate", 'both');
    out_padded = convn(x_padded, (factorial(p)/(-1/fs)^p * g(:,p+1))', 'same');
    out = out_padded(:, half_win+1:end-half_win);
end

end