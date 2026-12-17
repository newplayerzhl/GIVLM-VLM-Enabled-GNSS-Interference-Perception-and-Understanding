%% Calibrate interference impact thresholds from simulated GNSS acquisition
clearvars -except jamtypes_override; close all; clc;

script_dir = fileparts(mfilename('fullpath'));

addpath(fullfile(script_dir, 'Channel'));
addpath(fullfile(script_dir, 'GNSS_signals'), fullfile(script_dir, 'GNSS_signals', 'prn_codes'));
addpath(fullfile(script_dir, 'Init'));
addpath(fullfile(script_dir, 'Jammer_signals'));

%% JSR sweep configuration
cfg.random_seed = 1;
cfg.output_dir = fullfile(script_dir, 'JSR_Sweep_Results', 'generated');

cfg.jam_types = [2 3 4 5 6 7 8 9 10 11 12 13 14 15];
cfg.jsr_grid_dB = 0:2:50;
cfg.cnr_grid_dBHz = [40 43 45 47 50];
%cfg.cnr_grid_dBHz = [50];
% Increase this to 200-1000 for final threshold reporting.
cfg.num_trials_per_point = 100;

% Three impact classes based on acquisition success probability.
cfg.low_impact_success_prob = 0.90;
cfg.medium_impact_success_prob = 0.60;
cfg.classification_mode = 'relative_to_no_jam';

%% Acquisition configuration
cfg.search_band_Hz = 6000;
cfg.code_phase_step_samples = 20;
cfg.noncoh_count = 1;
cfg.peak_ratio_threshold = 1.5;
cfg.peak_mean_threshold = 16.1161; %18.4232 1e-3
cfg.coh_ms = 1;
cfg.doppler_step_Hz = floor(1 / (2 * cfg.coh_ms * 1e-3)) / 2;
cfg.coef_bits = 8;
cfg.use_fixed_point = false;
cfg.use_prn = 6;
cfg.option = 1;

if exist('jamtypes_override', 'var')
    cfg = applyConfigOverrides(cfg, jamtypes_override);
end

rng(cfg.random_seed, 'twister');

if ~exist(cfg.output_dir, 'dir')
    mkdir(cfg.output_dir);
end

result_csv = fullfile(cfg.output_dir, 'jamtypes_jsr_capture_probability.csv');
summary_csv = fullfile(cfg.output_dir, 'jamtypes_jsr_impact_thresholds.csv');
result_mat = fullfile(cfg.output_dir, 'jamtypes_jsr_sweep_results.mat');

results = struct([]);
summaries = struct([]);
row_idx = 0;
summary_idx = 0;

fprintf('JSR sweep started.\n');
fprintf('Jammer types: %s\n', mat2str(cfg.jam_types));
fprintf('JSR grid: %.1f to %.1f dB, %d points\n', ...
    cfg.jsr_grid_dB(1), cfg.jsr_grid_dB(end), numel(cfg.jsr_grid_dB));
fprintf('CNR grid: %s dB-Hz\n', mat2str(cfg.cnr_grid_dBHz));
fprintf('Trials per point: %d\n\n', cfg.num_trials_per_point);

baseline_probs = NaN(size(cfg.cnr_grid_dBHz));
for cnr_idx = 1:numel(cfg.cnr_grid_dBHz)
    cnr_dBHz = cfg.cnr_grid_dBHz(cnr_idx);
    success_count = 0;

    fprintf('Measuring no-jammer baseline, CNR %.1f dB-Hz\n', cnr_dBHz);
    for trial = 1:cfg.num_trials_per_point
        trial_result = runAcquisitionTrial(1, 0, cnr_dBHz, cfg);
        success_count = success_count + double(trial_result.capture_success);
    end

    baseline_probs(cnr_idx) = success_count / cfg.num_trials_per_point;
    fprintf('  No-jammer P_acq = %.3f\n\n', baseline_probs(cnr_idx));
end

for jam_type = cfg.jam_types
    jam_name = getJammerTypeNameLocal(jam_type);

    for cnr_idx = 1:numel(cfg.cnr_grid_dBHz)
        cnr_dBHz = cfg.cnr_grid_dBHz(cnr_idx);
        baseline_capture_probability = baseline_probs(cnr_idx);
        probs_for_threshold = NaN(size(cfg.jsr_grid_dB));
        impact_metric_for_threshold = NaN(size(cfg.jsr_grid_dB));

        fprintf('Sweeping jammer %d (%s), CNR %.1f dB-Hz\n', ...
            jam_type, jam_name, cnr_dBHz);
        fprintf('  Reference no-jammer P_acq = %.3f\n', baseline_capture_probability);

        for jsr_idx = 1:numel(cfg.jsr_grid_dB)
            jsr_dB = cfg.jsr_grid_dB(jsr_idx);

            success_count = 0;
            detected_count = 0;
            peak_ratio_sum = 0;
            peak_mean_sum = 0;
            gnss_power_sum = 0;
            jammer_power_sum = 0;
            noise_power_sum = 0;
            measured_jsr_sum = 0;

            for trial = 1:cfg.num_trials_per_point
                trial_result = runAcquisitionTrial(jam_type, jsr_dB, cnr_dBHz, cfg);

                success_count = success_count + double(trial_result.capture_success);
                detected_count = detected_count + double(trial_result.flag_acq);
                peak_ratio_sum = peak_ratio_sum + trial_result.peak_ratio_metric;
                peak_mean_sum = peak_mean_sum + trial_result.peak_mean_metric;
                gnss_power_sum = gnss_power_sum + trial_result.gnss_power;
                jammer_power_sum = jammer_power_sum + trial_result.jammer_power;
                noise_power_sum = noise_power_sum + trial_result.noise_power;
                measured_jsr_sum = measured_jsr_sum + trial_result.measured_jsr_dB;
            end

            capture_probability = success_count / cfg.num_trials_per_point;
            flag_acq_probability = detected_count / cfg.num_trials_per_point;
            impact_metric = getImpactMetric(capture_probability, baseline_capture_probability, cfg);
            impact_level = classifyImpact(impact_metric, cfg);
            probs_for_threshold(jsr_idx) = capture_probability;
            impact_metric_for_threshold(jsr_idx) = impact_metric;

            row_idx = row_idx + 1;
            results(row_idx).jam_type_value = jam_type;
            results(row_idx).jam_type_name = string(jam_name);
            results(row_idx).cnr_dBHz = cnr_dBHz;
            results(row_idx).jsr_dB = jsr_dB;
            results(row_idx).trials = cfg.num_trials_per_point;
            results(row_idx).successes = success_count;
            results(row_idx).baseline_capture_probability = baseline_capture_probability;
            results(row_idx).capture_probability = capture_probability;
            results(row_idx).impact_metric = impact_metric;
            results(row_idx).classification_mode = string(cfg.classification_mode);
            results(row_idx).impact_level = string(impact_level);
            results(row_idx).flag_acq_probability = flag_acq_probability;
            results(row_idx).peak_ratio_metric_mean = peak_ratio_sum / cfg.num_trials_per_point;
            results(row_idx).peak_mean_metric_mean = peak_mean_sum / cfg.num_trials_per_point;
            results(row_idx).gnss_power_mean = gnss_power_sum / cfg.num_trials_per_point;
            results(row_idx).jammer_power_mean = jammer_power_sum / cfg.num_trials_per_point;
            results(row_idx).noise_power_mean = noise_power_sum / cfg.num_trials_per_point;
            results(row_idx).measured_jsr_dB_mean = measured_jsr_sum / cfg.num_trials_per_point;

            fprintf('  JSR %5.1f dB: P_acq = %.3f, metric = %.3f, impact = %s\n', ...
                jsr_dB, capture_probability, impact_metric, impact_level);
        end

        impact_metric_mono = cummin(impact_metric_for_threshold);
        low_to_medium_jsr_dB = firstCrossing(cfg.jsr_grid_dB, impact_metric_mono, cfg.low_impact_success_prob);
        medium_to_high_jsr_dB = firstCrossing(cfg.jsr_grid_dB, impact_metric_mono, cfg.medium_impact_success_prob);

        summary_idx = summary_idx + 1;
        summaries(summary_idx).jam_type_value = jam_type;
        summaries(summary_idx).jam_type_name = string(jam_name);
        summaries(summary_idx).cnr_dBHz = cnr_dBHz;
        summaries(summary_idx).baseline_capture_probability = baseline_capture_probability;
        summaries(summary_idx).classification_mode = string(cfg.classification_mode);
        summaries(summary_idx).low_impact_rule = ...
            "impact_metric >= 0.90";
        summaries(summary_idx).medium_impact_rule = ...
            "0.60 <= impact_metric < 0.90";
        summaries(summary_idx).high_impact_rule = ...
            "impact_metric < 0.60";
        summaries(summary_idx).low_to_medium_jsr_dB = low_to_medium_jsr_dB;
        summaries(summary_idx).medium_to_high_jsr_dB = medium_to_high_jsr_dB;

        writeCurrentOutputs(results, summaries, result_csv, summary_csv, result_mat, cfg);
        fprintf('  Saved current results.\n\n');
    end
end

writeCurrentOutputs(results, summaries, result_csv, summary_csv, result_mat, cfg);

fprintf('JSR sweep finished.\n');
fprintf('Point results: %s\n', result_csv);
fprintf('Threshold summary: %s\n', summary_csv);
fprintf('MAT backup: %s\n', result_mat);

function trial_result = runAcquisitionTrial(jam_type, jsr_dB, cnr_dBHz, cfg)
ParamGNSS = Fct_GNSS_parameters(cfg.option);
ParamGNSS.SV_Number = cfg.use_prn;
ParamGNSS.CNR_dBHz = cnr_dBHz;
ParamGNSS.CNR_dBHz_Length = 1;

ParamJam = Fct_Jammer_parameters(ParamGNSS);
ParamJam.JSR_dB_Vec = jsr_dB;
ParamJam.JSR_dB_Length = 1;

gnssband = 1;

ParamSim = Fct_Sim_parameters(ParamGNSS, cfg.option);
ParamSim.Nc = cfg.coh_ms * cfg.noncoh_count;
ParamSim.SamplesPerms = ParamSim.Fs * 1e-3 * (ParamGNSS.SF(gnssband) / 1023);
ParamSim.TotalSamples = round(ParamSim.Nc * ParamSim.SamplesPerms);

ParamChannel = Fct_Channel_parameters(ParamGNSS, ParamJam);

trueCodePhase = randi([0, ParamSim.TotalSamples - 1]);
trueDop = (2 * rand() - 1) * ParamChannel.Max_Doppler_S2A(gnssband);

Channel = Fct_Channel_Gen( ...
    ParamChannel, ParamGNSS, ParamJam, ParamSim, gnssband, cfg.option);

[I, Q, prncode] = GNSSsignalgen( ...
    cfg.use_prn, ...
    ParamGNSS.GNSS_Band{gnssband}, ...
    ParamSim.Fs, ...
    ParamSim.Nc);

GNSS_sign = (I + 1j * Q).';
GNSS_sign = circshift(GNSS_sign, trueCodePhase);

GNSS_sign_withch = Fct_add_ch_to_inputsig( ...
    GNSS_sign, ...
    Channel.Alpha_chS2A, ...
    Channel.DelS2A, ...
    trueDop, ...
    ParamSim.Nc);

[GNSS_sign_withch_awgn, noise_gen] = Fct_add_awgn( ...
    GNSS_sign_withch, ...
    ParamGNSS, ...
    ParamSim, ...
    cnr_dBHz, ...
    gnssband);

[Interf_sign_withch, ~] = Fct_Jammer_gen( ...
    ParamJam, ...
    ParamChannel, ...
    ParamSim, ...
    Channel, ...
    1, ...
    jam_type, ...
    gnssband);

GNSS_plus_Jammer_awgn = GNSS_sign_withch_awgn + Interf_sign_withch;

acqResult = quantizedAcquisitionSinglePRN( ...
    GNSS_plus_Jammer_awgn, ...
    cfg.use_prn, ...
    prncode, ...
    ParamSim.Fs, ...
    ParamGNSS.ChipRate_Hz, ...
    ParamGNSS.SF, ...
    0, ...
    cfg.search_band_Hz, ...
    cfg.doppler_step_Hz, ...
    cfg.coh_ms, ...
    cfg.noncoh_count, ...
    cfg.code_phase_step_samples, ...
    cfg.peak_ratio_threshold, ...
    cfg.peak_mean_threshold, ...
    cfg.coef_bits, ...
    cfg.use_fixed_point);

acqResult.carrierFreq = -acqResult.carrierFreq;

samplesPerCodeLabel = size(acqResult.resultsRaw, 2);
trueCodePhase_mod = mod(trueCodePhase, samplesPerCodeLabel);

dopplerErrorHz = acqResult.carrierFreq - trueDop;

codePhaseErr = mod( ...
    acqResult.codePhase - trueCodePhase_mod, ...
    samplesPerCodeLabel);

codePhaseErrorCircular = min( ...
    codePhaseErr, ...
    samplesPerCodeLabel - codePhaseErr);

capture_success = ...
    abs(codePhaseErrorCircular) < cfg.code_phase_step_samples && ...
    abs(dopplerErrorHz) < cfg.doppler_step_Hz;

trial_result.capture_success = capture_success;
trial_result.flag_acq = logical(acqResult.detected);
trial_result.estimated_doppler_hz = acqResult.carrierFreq;
trial_result.estimated_code_phase = acqResult.codePhase;
trial_result.true_doppler_hz = trueDop;
trial_result.true_code_phase_sample = trueCodePhase;
trial_result.doppler_error_hz = dopplerErrorHz;
trial_result.code_phase_error_circular = codePhaseErrorCircular;
trial_result.peak_ratio_metric = acqResult.peakMetric;
trial_result.peak_mean_metric = acqResult.peakmeanMetric;
trial_result.gnss_power = mean(abs(GNSS_sign_withch).^2);
trial_result.jammer_power = mean(abs(Interf_sign_withch).^2);
trial_result.noise_power = mean(abs(noise_gen).^2);
trial_result.measured_jsr_dB = 10 * log10(trial_result.jammer_power / max(trial_result.gnss_power, eps));
end

function result = quantizedAcquisitionSinglePRN( ...
    signal, PRN, localCode, FS, CODE_FREQ, CODE_LENGTH, IF_FREQ, ...
    searchBand, dopplerStep, cohMs, noncohCount, codePhaseStep, ...
    peakRatioThreshold, peakMeanThreshold, coefBits, useFixedPoint)

localCode = localCode(:).';
samplesPerCode = round(FS / (CODE_FREQ / CODE_LENGTH));
samplesPerChip = FS / CODE_FREQ;

if numel(localCode) < samplesPerCode
    error('Local code is too short. Need %d samples, got %d.', ...
        samplesPerCode, numel(localCode));
end
localCode = localCode(1:samplesPerCode);

cohSamples = round(cohMs * samplesPerCode);
if cohSamples < 1
    error('cohMs is too small: coherent integration has fewer than one sample.');
end

numFullPeriods = floor(cohSamples / samplesPerCode);
tailSamples = cohSamples - numFullPeriods * samplesPerCode;

totalNeeded = cohSamples * noncohCount;

if length(signal) < totalNeeded
    error('Input signal is too short. Need %d samples, got %d.', ...
        totalNeeded, length(signal));
end

signal = signal(1:totalNeeded);

freqBins = (IF_FREQ-searchBand):dopplerStep:(IF_FREQ+searchBand);
numFreqBins = numel(freqBins);

codePhaseCandidates = 1:codePhaseStep:samplesPerCode;
if codePhaseCandidates(end) ~= samplesPerCode
    codePhaseCandidates = [codePhaseCandidates, samplesPerCode];
end

result.detected = false;
result.PRN = PRN;
result.codePhase = 0;
result.carrierFreq = 0;
result.maxValue = 0;
result.leftValue = 0;
result.rightValue = 0;
result.peakMetric = 0;
result.peakmeanMetric = 0;
result.resultsRaw = [];
result.results20 = [];
result.bestFreqBinIdx = 1;
result.freqBins = freqBins;
result.codePhaseCandidates = codePhaseCandidates;
result.cohSamples = cohSamples;
result.numFullPeriods = numFullPeriods;
result.tailSamples = tailSamples;

codeFFT = conj(fft(localCode));
resultsRaw = zeros(numFreqBins, samplesPerCode);

ts = 1 / FS;

for frqIdx = 1:numFreqBins
    fd = freqBins(frqIdx);

    noncohPower = zeros(1, samplesPerCode);

    for blk = 1:noncohCount
        idxStart = (blk - 1) * cohSamples + 1;
        idxEnd = blk * cohSamples;
        sigBlock = signal(idxStart:idxEnd);

        n = 0:(cohSamples - 1);
        carrier = exp(-1j * 2 * pi * fd * n * ts);

        if useFixedPoint
            carrierQ = quantizeComplexQ(carrier, coefBits);
            bb = fixedComplexMultiply(sigBlock, carrierQ, coefBits);
        else
            bb = sigBlock .* carrier;
        end

        segsum = zeros(1, samplesPerCode);

        for m = 1:numFullPeriods
            p1 = (m - 1) * samplesPerCode + 1;
            p2 = m * samplesPerCode;
            seg = bb(p1:p2);
            segsum = segsum + seg;
        end

        if tailSamples > 0
            p1 = numFullPeriods * samplesPerCode + 1;
            p2 = p1 + tailSamples - 1;
            segTail = bb(p1:p2);

            segTailPad = zeros(1, samplesPerCode);
            segTailPad(1:tailSamples) = segTail;

            segsum = segsum + segTailPad;
        end

        segFFT = fft(segsum);
        corrComplex = ifft(segFFT .* codeFFT);

        noncohPower = noncohPower + abs(corrComplex).^2;
    end

    resultsRaw(frqIdx, :) = noncohPower;
end

resultsSearch = resultsRaw(:, codePhaseCandidates);

[peakSize, linearIdx] = max(resultsSearch(:));
[freqBinIdx, codeCandIdx] = ind2sub(size(resultsSearch), linearIdx);
codePhase = codePhaseCandidates(codeCandIdx);

rowBest = resultsRaw(freqBinIdx, :);
exclusionRadius = max(1, round(samplesPerChip));

validMask = true(1, samplesPerCode);
excludeIdx = mod((codePhase-exclusionRadius : codePhase+exclusionRadius) - 1, samplesPerCode) + 1;
validMask(excludeIdx) = false;

secondPeakSize = max(rowBest(validMask));
peakMetric = peakSize / max(secondPeakSize, eps);

noiseMean = (sum(resultsRaw(:)) - peakSize) / max(numel(resultsRaw) - 1, 1);
peakmeanMetric = peakSize / max(noiseMean, eps);
if peakmeanMetric >= peakMeanThreshold
    result.detected = true;
end

max20 = 2^20 - 1;
globalMax = max(resultsRaw(:));
if globalMax > 0
    scale20 = 0.95 * max20 / globalMax;
else
    scale20 = 1;
end

results20 = round(resultsRaw * scale20);
results20(results20 < 0) = 0;
results20(results20 > max20) = max20;

leftIdx = mod(codePhase - 2, samplesPerCode) + 1;
rightIdx = mod(codePhase, samplesPerCode) + 1;

result.codePhase = codePhase - 1;
result.carrierFreq = round(freqBins(freqBinIdx));
result.maxValue = results20(freqBinIdx, codePhase);
result.leftValue = results20(freqBinIdx, leftIdx);
result.rightValue = results20(freqBinIdx, rightIdx);
result.peakMetric = peakMetric;
result.peakmeanMetric = peakmeanMetric;
result.resultsRaw = resultsRaw;
result.results20 = results20;
result.bestFreqBinIdx = freqBinIdx;
result.freqBins = freqBins;
result.codePhaseCandidates = codePhaseCandidates;
end

function y = fixedComplexMultiply(x, cQ, numBits)
xr = real(x);
xi = imag(x);
cr = real(cQ);
ci = imag(cQ);

yr = fixedPointMultiplyQ(xr, cr, numBits) - fixedPointMultiplyQ(xi, ci, numBits);
yi = fixedPointMultiplyQ(xr, ci, numBits) + fixedPointMultiplyQ(xi, cr, numBits);

y = yr + 1j * yi;
end

function result = fixedPointMultiplyQ(a, b, numBits)
scale = 2^(numBits - 2);
prodVal = double(a) .* double(b);
result = round(prodVal / scale);

maxVal = 2^(numBits + 2) - 1;
minVal = -2^(numBits + 2);
result(result > maxVal) = maxVal;
result(result < minVal) = minVal;
end

function quantized = quantizeComplexQ(signal, numBits)
scale = 2^(numBits - 2);
maxVal = 2^(numBits - 1) - 1;
minVal = -2^(numBits - 1);

qr = round(real(signal) * scale);
qi = round(imag(signal) * scale);

qr(qr > maxVal) = maxVal;
qr(qr < minVal) = minVal;
qi(qi > maxVal) = maxVal;
qi(qi < minVal) = minVal;

quantized = qr + 1j * qi;
end

function impact_metric = getImpactMetric(capture_probability, baseline_capture_probability, cfg)
switch cfg.classification_mode
    case 'absolute'
        impact_metric = capture_probability;
    case 'relative_to_no_jam'
        impact_metric = capture_probability / max(baseline_capture_probability, eps);
    otherwise
        error('Unsupported classification_mode: %s', cfg.classification_mode);
end
end

function impact_level = classifyImpact(impact_metric, cfg)
if impact_metric >= cfg.low_impact_success_prob
    impact_level = "low";
elseif impact_metric >= cfg.medium_impact_success_prob
    impact_level = "medium";
else
    impact_level = "high";
end
end

function threshold_jsr = firstCrossing(jsr_grid_dB, probabilities, threshold)
idx = find(probabilities < threshold, 1, 'first');
if isempty(idx)
    threshold_jsr = NaN;
else
    threshold_jsr = jsr_grid_dB(idx);
end
end

function writeCurrentOutputs(results, summaries, result_csv, summary_csv, result_mat, cfg)
if ~isempty(results)
    result_table = struct2table(results);
    writetable(result_table, result_csv);
else
    result_table = table();
end

if ~isempty(summaries)
    summary_table = struct2table(summaries);
    writetable(summary_table, summary_csv);
else
    summary_table = table();
end

save(result_mat, 'result_table', 'summary_table', 'cfg');
end

function name = getJammerTypeNameLocal(jam_type)
switch jam_type
    case 1
        name = 'no_jamming';
    case 2
        name = 'single_tone_AM';
    case 3
        name = 'single_chirp';
    case 4
        name = 'frequency_hopper';
    case 5
        name = 'single_tone_FM';
    case 6
        name = 'dual_chirp';
    case 7
        name = 'generic_multi_chirp';
    case 8
        name = 'borio_like_chirp';
    case 9
        name = 'DME';
    case 10
        name = 'narrowband_noise';
    case 11
        name = 'multi_tone_AM';
    case 12
        name = 'multi_tone_FM';
    case 13
        name = 'pulse_train_jammer';
    case 14
        name = 'triangular_chirp';
    case 15
        name = 'pulsed_chirp';
    otherwise
        name = sprintf('unknown_type_%d', jam_type);
end
end

function cfg = applyConfigOverrides(cfg, override)
fields = fieldnames(override);
for ii = 1:numel(fields)
    cfg.(fields{ii}) = override.(fields{ii});
end
end
