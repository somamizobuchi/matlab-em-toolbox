# EM Toolbox

## Notes on return types
Ideally, I would like to unify data types returned by functions related to 
segmentation (e.g. periods of saccades, drift, blinks, trials, ISI), 
basically anything with a start index, end index, and metadata. Below is a 
an example structure that I'm using: 


| column name | data type | description |
| :---------- | :---------- |:---------- |
| `start_idx` | positive integer | Event start index (inclusive) |
| `end_idx`   | positive integer | Event end index (inclusive) |
| `type`      | string           | Event type (e.g. "saccade", "drift")
| `info`      | cell             | Metadata



## Segmentation
Start by running `test_detect_ems.m`, which shows example usage of `detect_ems` function. `test_data.mat` is a file containing a sample trace (DDPI) containing a good mixture of saccades, microsaccades, fixations, and blinks. When adapting to your own data, try default parameters first. If you find that the defaults are not suitable, start by adjusting `"lpf_fc"` which is the low-pass filter cutoff frequency (in Hz) which operates on the saccade speed. This parameter will control how much overshoots in saccade position will appear as distinct lobes in the speed. Lowering the cutoff will tend to merge nearby lobes together but may cause innacurate saccade enpoint detection. Next, try adjusting `"saccade_min_prominence"` and `"saccade_max_width"`. These parameters will be passed into MATLAB's `findpeaks` function internally and contorls peak detection for saccades in the speed traces.
