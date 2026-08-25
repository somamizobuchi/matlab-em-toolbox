function frameLen = sg_framelen(fc, p, fs)
    % Approximate SG frame length using Schafer's 3-dB cutoff relation.
    
    frameLen = (fs / fc) * sqrt( ...
        3 * (p + 1) * (p + 2) / ...
        (pi^2 * (2 * p + 3)));

    % SG frame length must be odd and > polynomial order
    frameLen = 2 * round((frameLen - 1) / 2) + 1;

    if frameLen <= p
        frameLen = p + 2;
        if mod(frameLen, 2) == 0
            frameLen = frameLen + 1;
        end
    end
end