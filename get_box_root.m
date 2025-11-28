function box_root = get_box_root()
    if ismac
        [status, username] = system("whoami");
        if status ~= 0
            error("Received %d running `whoami`", status);
        end
        box_root = fullfile("/Users", username, "Library/CloudStorage/Box-Box/APLab-Projects");
    elseif ispc
        [status, username] = system("echo %USERNAME%");
        if status ~= 0
            error("Received %d running `echo %USERNAME%`", status);
        end
        box_root = fullfile("C:\\Users", strtrim(username), "Box", "APLab-Projects");
    else
        error("This function doesn't support your system");
    end

    % Check that it exists
    if exist(box_root, "dir") ~= 7 
        error("Box path does not exist: %s", box_root);
    end
end