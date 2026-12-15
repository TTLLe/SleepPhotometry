# SleepPhotometry

MATLAB code for TTL synchronization and validation, fiber photometry preprocessing, and alignment of fiber photometry signals with EEG/EMG-derived sleep states.

## Contents

- [System requirements](#system-requirements)
- [Repository structure](#repository-structure)
- [Download and data preparation](#download-and-data-preparation)
- [1. TTL synchronization and validation](#1-ttl-synchronization-and-validation)
- [2. Fiber photometry preprocessing](#2-fiber-photometry-preprocessing)
- [3. Sleep–photometry alignment](#3-sleepphotometry-alignment)
- [Acknowledgements](#acknowledgements)
- [Citation](#citation)

## System requirements

- MATLAB R2025b (MathWorks, Natick, MA, USA), the release used for the study.
- No additional MATLAB toolboxes or third-party MATLAB packages are expected to be required for the offline analysis workflows based on source inspection. A clean-install dependency check has not been performed.
- No acquisition hardware is required for offline analysis of the supplied example datasets.
- For new TTL pulse generation only: an FTDI USB-to-serial device with RTS control and a compatible serial-port driver (VCP), if required. The supplied standalone GUI uses Windows COM-port names. FTDI drivers are available at https://ftdichip.com/drivers/.

## Repository structure

```text
SleepPhotometry/
├── README.md
├── .gitignore
├── TTLalignment/
│   ├── ttl_sync_workflow.m
│   ├── ttl_random_5h_gui.m
│   ├── example_data/
│   │   ├── photometry/
│   │   ├── sleep/
│   │   └── ftdi/
│   │       └── TTL command log (.txt)
│   └── reference_output/
├── PhotometryAnalysis/
│   ├── photometry_workflow.m
│   ├── example_data/
│   └── reference_output/
└── SleepPhotometryAlignment/
    ├── sleep_photometry_workflow.m
    ├── example_data/
    └── reference_output/
```

The TTL validation experiment uses a separate 100-pulse dataset. The photometry preprocessing and sleep-alignment examples use the Mouse 4019 recording. The processed photometry CSV supplied in `PhotometryAnalysis/reference_output/` is also included in `SleepPhotometryAlignment/example_data/photometry/`, so the sleep-alignment example can be run independently.

## Download and data preparation

1. Clone this repository or use **Code > Download ZIP** on GitHub. If downloading the repository as a ZIP, extract it first.
2. Two large example CSV files are distributed as individual ZIP archives. Before running the corresponding analysis, manually extract each archive **into the same directory as the archive**, preserving the original CSV filename:

   | ZIP archive (relative to repository root) | Expected extracted CSV (in the same directory) |
   | --- | --- |
   | `TTLalignment/example_data/photometry/SaveData_20261211357event.zip` | `SaveData_20261211357event.csv` |
   | `PhotometryAnalysis/example_data/SaveData_20267231428cal_CH1.zip` | `SaveData_20267231428cal_CH1.csv` |

   Do not extract into an additional nested folder. For example, the TTL workflow expects:

   ```text
   TTLalignment/example_data/photometry/
   ├── SaveData_20261211357event.zip
   └── SaveData_20261211357event.csv
   ```

3. Open the desired module folder in MATLAB and run its workflow as described below.

No preparation script or installation step is required. The sleep-alignment input CSV is already included uncompressed.

The reference output archive `SleepPhotometryAlignment/reference_output/Aligned_Photometry_Sleep.zip` contains `Aligned_Photometry_Sleep.csv`. Extract it into the same directory only if you wish to inspect or compare the reference CSV; it is not an input to any workflow.

New results are written to the respective module's `output/` directory, which is created by the workflow. The supplied reference outputs are kept separately in `reference_output/`.

## 1. TTL synchronization and validation

Shared TTL synchronization between fiber photometry and EEG/EMG, with supplementary FTDI command-log verification.

### Scripts and inputs

- `TTLalignment/ttl_sync_workflow.m`: offline synchronization and validation.
- `TTLalignment/ttl_random_5h_gui.m`: standalone FTDI pulse-generation and logging GUI for experimental acquisition.
- `TTLalignment/example_data/photometry/SaveData_20261211357event.csv`: native photometry digital-input record (extract from the bundled ZIP).
- `TTLalignment/example_data/sleep/13_55_22_119.txt`: EEG/EMG event log.
- `TTLalignment/example_data/ftdi/TTL_5h_20261201_135753_tp4e4e324b_88d7_4b33_a67c_57e5d072aee9.txt`: FTDI command log.

### Run the offline workflow

After extracting the native photometry CSV, open the `TTLalignment` folder in MATLAB and run:

```matlab
R = ttl_sync_workflow;
```

Paths are resolved relative to the MATLAB source file. The analysis requires no connected acquisition hardware.

### Synchronization and analysis

A common FTDI RTS-controlled TTL signal is distributed to both acquisition systems through a BNC splitter. The validation schedule consists of 100 randomized pulses over 5 h, with a 20 ms target HIGH duration and a minimum planned gap of 5 s.

Photometry TTL onsets are extracted from DI1 rising edges (time in column 7, in seconds despite the header `ms`). EEG/EMG TTLs are extracted from event code `1`. Events are paired chronologically and checked by count and inter-pulse intervals.

The first and last TTLs define an affine mapping of photometry timestamps to the EEG/EMG time axis. Signed error is corrected photometry time minus EEG/EMG time, in milliseconds. The remaining 98 TTLs are used for validation.

FTDI verification compares raw inter-pulse intervals across the three records and separately maps both acquisition clocks to the FTDI software clock. The reference is the HIGH-command return timestamp, not a measured electrical rising edge.

### Outputs and expected results

| File | Description |
|---|---|
| `ttl_alignment.csv` | Paired TTL timestamps, corrected photometry times and signed errors. |
| `ttl_alignment.png` / `.svg` | A: TTL distributions; B: signed alignment residuals. |
| `ttl_ftdi_validation.csv` | Three-way timestamps, intervals, interval differences and FTDI-referenced residuals. |
| `ttl_ftdi_summary.json` | Event counts, command status, mappings and error statistics. |

The reference results were generated using MATLAB R2025b and are provided for comparison.


Expected primary results: 100 paired TTLs, 98 held-out events, RMSE 3.89 ms, P95 absolute error 6.66 ms, and maximum absolute error 12.27 ms.

### Optional settings

To omit FTDI verification, use `R = ttl_sync_workflow("raw",struct('commandFile',""));`. Custom input paths, event counts and timestamp unit factors can be supplied through `cfg`.

### Optional: FTDI pulse generation

For new experimental acquisitions, open `TTLalignment/` in MATLAB and run the standalone control program:

```matlab
ttl_random_5h_gui
```

Select the appropriate serial port, connect, and start the acquisition. The program records its command log in the MATLAB current folder. Verify TTL voltage, RTS polarity, grounding, input loading and electrical pulse timing before connecting the acquisition systems. The software hold duration is a target, not a measured pulse width.

The standalone acquisition program is preserved unchanged. The offline `ttl_sync_workflow.m` is separate from pulse generation and does not require the GUI or any connected hardware to reproduce the supplied reference results.

## 2. Fiber photometry preprocessing

CH1 (Mouse 4019, PZ).

### Input format

The supplied raw example is `PhotometryAnalysis/example_data/SaveData_20267231428cal_CH1.csv`, distributed as a ZIP archive.

For other acquisition systems, extract fluorescence values and timestamps from the recording files (e.g., TDMS, CSV or MAT) and convert them to the following CSV format:

```csv
Channel,Time_s,Fluorescence,ManualMark,WavelengthCode,VideoMark
1,0.025,42.1,0,1,0
1,0.037,53.2,0,2,0
```

- Channel: 1 (CH1, PZ).
- Time_s: elapsed acquisition time in seconds.
- Fluorescence: recorded fluorescence intensity.
- ManualMark: manual marker field (use 0 if unavailable).
- WavelengthCode: 1 = 405 nm; 2 = 470 nm. Other valid codes are not used in the analysis.
- VideoMark: video marker field (use 0 if unavailable).

Include a header row, use a common acquisition clock, and arrange samples chronologically.

### Run

After extracting the raw example CSV, open the `PhotometryAnalysis` folder in MATLAB and run:

```matlab
photometry_workflow
```

For a different input file, run `photometry_workflow('path/to/recording.csv')`. The optional second and third arguments specify the output directory and resampling rate, respectively.

### Processing

1. Extract CH1 signals at 405 and 470 nm.
2. Resample to 40 Hz by nearest-neighbor interpolation. Distribute duplicate timestamps between adjacent unique times; fill out-of-range samples with 0.1.
3. Perform independent second-order polynomial baseline correction for the 405- and 470-nm signals:

   - Select the resampled samples within the specified fitting interval, from index `i1` to `i2` (inclusive).
   - Fit `q(u) = c2*u^2 + c1*u + c0` to the fluorescence values by least squares (`polyfit`, degree 2), where `u` is the sample index within the fitting interval, centered and scaled for numerical stability.
   - Subtract the fitted polynomial to obtain the residual `r = F - q(u)`. Within the fitting interval, use `r + F(i1-1) - r(1)` as the corrected signal.
   - Leave samples before the fitting interval unchanged. Shift all samples after the interval by `F_corrected(i2) - F(i2+1)` to maintain continuity at the end boundary. The first corrected sample is matched to the preceding sample at the start boundary.
4. Regress the corrected 470-nm signal (Y) on the corrected 405-nm reference (X). The corrected signal is `Y - (b0 + b1*X) + mean(Y_fit)`.

| Parameter | Value |
| --- | --- |
| Recording start | 420 s |
| Sampling rate | 40 Hz |
| Polynomial order | 2 |
| 405-nm baseline fit | 982.1547–18893.994 s |
| 470-nm baseline fit | 982.1547–18893.994 s |
| Reference fit | 982.1547–18893.994 s |

Adjust the recording start and fitting intervals for other recordings. Baseline fitting must begin after the first resampled sample.

### Outputs

Files are saved in `output/`:

- `Processed_Photometry.csv`: Time_s, CH1.
- `CH1_Photometry_Correction.png` / `.svg`: raw 470-nm, baseline-corrected 470-nm and 405-corrected 470-nm signals.

`reference_output/` contains the example results.

The reference `Processed_Photometry.csv` contains 739,841 samples at 40 Hz. CH1 is the corrected fluorescence in arbitrary units (a.u.).

## 3. Sleep–photometry alignment

CH1 (Mouse 4019, PZ).

### Inputs

The following paths are relative to `SleepPhotometryAlignment/`:

- `example_data/photometry/Processed_Photometry.csv`: corrected CH1 fluorescence (Time_s, CH1).
- `example_data/sleep/Sleep_Scoring_4019.xlsx`: 4-s sleep epochs (W = Wake, NR = NREM, R = REM).
- `example_data/TTL_Pairs.csv`: paired TTL timestamps (TTL, PhotometryTime_s, SleepDeviceTime_s).

All inputs for this module are included uncompressed.

### Run

Open the `SleepPhotometryAlignment` folder in MATLAB and run:

```matlab
R = sleep_photometry_workflow;
```

### Alignment

The time mapping follows the two-point synchronization method used in the TTL alignment validation workflow.

1. **TTL pairing.** Read the paired photometry (`p`) and sleep-device (`e`) TTL times in seconds. Verify that both timestamp sequences increase strictly and that corresponding inter-pulse intervals agree. The maximum absolute interval difference must be less than 25% of the shortest inter-pulse interval across the two devices.

2. **Two-point clock correction.** Use only the first and last TTL pairs as anchors. For `N` paired events, calculate:

   ```text
   a = (e(N) - e(1)) / (p(N) - p(1))
   b = e(1) - a * p(1)
   SleepLogTime_s = e(1) + a * (PhotometryTime_s - p(1))
                  = a * PhotometryTime_s + b
   ```

   The scale factor `a` corrects relative clock drift, and the intercept `b` corrects the time offset. Apply this mapping to every CH1 sample timestamp.

3. **Independent TTL validation.** Calculate signed timing residuals as `1000 * (corrected photometry TTL time - sleep-device TTL time)` in milliseconds. Exclude the two fitted anchors from validation.

   | TTL | Photometry time (s) | Sleep-device time (s) | Residual (ms) |
   | --- | ---: | ---: | ---: |
   | 1 | 544.194 | 18.041589 | 0 (anchor) |
   | 2 | 548.785 | 22.633989 | -1.45 |
   | 3 | 18885.804 | 18359.435689 | +9.29 |
   | 4 | 18893.994 | 18367.634889 | 0 (anchor) |

   For the two independent validation events, `RMSE = sqrt(mean(residual^2)) = 6.65 ms` and the maximum absolute residual is 9.29 ms.

4. **Sleep epoch assignment.** Subtract the sleep scoring origin from `SleepLogTime_s` to obtain `SleepTime_s`. Retain samples within the scored recording and calculate `EpochIndex = floor(SleepTime_s / 4)`. Assign the corresponding manual sleep state (W, NR or R) to each sample. Epoch indices start at zero, and each epoch includes its start but excludes its end.

For the supplied example, the sleep scoring origin is 0.453989 s (`sleepStart`), and the epoch duration is 4 s (`epochSec`). These values and the four paired TTLs correspond to the supplied recording. Review recording-specific parameters before applying the workflow to other recordings.

### Outputs

Files are saved in `output/`:

- `Aligned_Photometry_Sleep.csv`: PhotometryTime_s, SleepLogTime_s, SleepTime_s, EpochIndex, SleepState, CH1.
- `ttl_alignment.csv`: paired TTL timestamps and residuals.
- `TTL_Alignment_Table.png` / `.svg`: TTL alignment results.
- `PZ_Sleep_Photometry_Alignment.png` / `.svg`: full-recording sleep states and corrected CH1 fluorescence (scale bar: 5 a.u.).

`reference_output/` contains the example results.

The reference aligned CSV contains 735,368 samples and is provided as `Aligned_Photometry_Sleep.zip`. It can be extracted manually for comparison with the newly generated output.

## Acknowledgements

The fiber photometry preprocessing code was adapted from the following software to meet the specific analysis requirements of this study:

ThinkerTech Nanjing BioScience Inc. (2024). *AnalysisPackageForTrippleColorOGFiberPhotometry* (Version v1) [Software]. Zenodo. https://doi.org/10.5281/zenodo.11363248

The original software is licensed under the [Creative Commons Attribution 4.0 International License (CC BY 4.0)](https://creativecommons.org/licenses/by/4.0/).

## Citation

This repository contains the MATLAB code associated with our manuscript.

Until the manuscript is published, please cite this repository: https://github.com/TTLLe/SleepPhotometry.

Full citation details will be provided upon publication.
