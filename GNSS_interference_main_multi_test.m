%% GNSS_interference_main_multi_test.m
% Generate a fixed-JSR multiple-jammer STFT test set.
%
% Design principle:
%   - GNSS waveforms are generated only by the existing GNSSsignalgen().
%
% Outputs:
%   output_root/
%     views/stft_author_bmp/*.bmp      author-style monochrome STFT image
%     labels/interference_labels.jsonl image + receiver context + target labels
%     dense_captions.jsonl             English RF captions without code-level provenance
%     manifest.mat                     MATLAB manifest
%   Raw per-sample .mat files are disabled by default.

clear; close all; clc;

project_root = fileparts(mfilename('fullpath'));
addpath(fullfile(project_root, 'prn_codes'));
%% ------------------------------------------------------------------------
%% User configuration
%% ------------------------------------------------------------------------
cfg = GNSSLLM_defaultConfig();
cfg.output_root = fullfile(project_root, 'generated', 'test_multi');

% Optional interactive override. Disabled by default for unattended runs.
if cfg.prompt_for_sample_size
    tmp = input(sprintf('Number of samples to generate [%d]: ', cfg.sample_size), 's');
    if ~isempty(strtrim(tmp))
        cfg.sample_size = str2double(tmp);
    end
end

% rng(cfg.random_seed);
GNSSLLM_makeDirs(cfg);

fprintf('\nGenerating %d samples into: %s\n', cfg.sample_size, cfg.output_root);
fprintf('Fixed per-source JSR test grid = %s dB; %d samples per JSR group.\n', ...
    mat2str(cfg.jsr_values_dB), cfg.samples_per_jsr);
fprintf('Receiver parameters are randomized per sample. L1 disabled; Fs candidates = %s MHz, duration candidates = %s ms\n', ...
    mat2str(cfg.sample_rate_Hz_candidates/1e6), mat2str(cfg.duration_ms_candidates));

%% ------------------------------------------------------------------------
%% Base repo parameters
%% ------------------------------------------------------------------------
Option = 1;  % synthetic only
ParamGNSS_base = Fct_GNSS_parameters(Option);
ParamJam_base  = Fct_Jammer_parameters(ParamGNSS_base);
ParamSim_base  = Fct_Sim_parameters(ParamGNSS_base, Option);

%% ------------------------------------------------------------------------
%% JSONL files
%% ------------------------------------------------------------------------
label_jsonl = fullfile(cfg.output_root, 'labels', 'interference_labels.jsonl');
caption_jsonl = fullfile(cfg.output_root, 'dense_captions.jsonl');
label_fid = fopen(label_jsonl, 'w');
caption_fid = fopen(caption_jsonl, 'w');
if label_fid < 0 || caption_fid < 0
    error('Cannot open JSONL output files.');
end
cleanupObj = onCleanup(@() GNSSLLM_closeFiles(label_fid, caption_fid));

manifest = struct([]);

%% ------------------------------------------------------------------------
%% Main generation loop
%% ------------------------------------------------------------------------
for kk = 1:cfg.sample_size
    scenario = GNSSLLM_sampleScenario(cfg, kk);

    [rx_iq, gnss_iq, jammer_iq, scenario] = GNSSLLM_generateSample( ...
        scenario, cfg, Option, ParamGNSS_base, ParamJam_base, ParamSim_base);

    % Save author-style STFT image.
    scenario.files = GNSSLLM_saveOutputs(rx_iq, gnss_iq, jammer_iq, scenario, cfg);

    % Generate text labels/captions from the in-memory scenario.
    input_context = GNSSLLM_makeInputContext(scenario);
    caption = GNSSLLM_denseCaption(scenario, input_context);
    target_label = GNSSLLM_makeTargetLabel(scenario);

    if cfg.save_raw_mat
        save(fullfile(cfg.output_root, scenario.files.raw_mat), 'rx_iq', 'gnss_iq', 'jammer_iq', ...
            'input_context', 'caption', 'target_label', '-v7.3');
    end

    % Per-sample metadata JSON is intentionally disabled.

    fprintf(label_fid, '%s\n', jsonencode(struct( ...
        'sample_id', scenario.sample_id, ...
        'input', input_context, ...
        'raw_mat', scenario.files.raw_mat, ...
        'target', target_label)));

    fprintf(caption_fid, '%s\n', jsonencode(struct( ...
        'sample_id', scenario.sample_id, ...
        'input', input_context, ...
        'caption', caption)));

    manifest(kk).sample_id = scenario.sample_id; 
    manifest(kk).raw_mat = scenario.files.raw_mat; 
    manifest(kk).stft_author_bmp = scenario.files.stft_author_bmp; 
    manifest(kk).sample_rate_Hz = scenario.receiver.sample_rate_Hz; 
    manifest(kk).center_frequency_Hz = scenario.receiver.center_frequency_Hz; 
    manifest(kk).duration_ms = scenario.receiver.duration_ms; 
    manifest(kk).num_interferences = scenario.num_interferences;
    manifest(kk).jammer_types = {scenario.interferences.type_name};
    manifest(kk).jsr_dB = [scenario.interferences.jsr_dB];
    manifest(kk).aggregate_jsr_dB = scenario.aggregate_jsr_dB;
    manifest(kk).test_jsr_group_dB = scenario.test_jsr_group_dB;
    manifest(kk).jammer_type_codes = [scenario.interferences.type_code];
    manifest(kk).scene_cn0_dBHz = scenario.estimated_scene_cn0_dBHz;
    manifest(kk).true_scene_cn0_dBHz = scenario.scene_cn0_dBHz;
    manifest(kk).target_frequency_regions = {scenario.interferences.target_frequency_region};
    manifest(kk).target_frequency_center_px = [scenario.interferences.target_frequency_center_px];
    manifest(kk).frequency_regions = {scenario.interferences.frequency_region};
    manifest(kk).applied_frequency_shifts_Hz = [scenario.interferences.applied_frequency_shift_Hz];

    if mod(kk, max(1, floor(cfg.sample_size/20))) == 0 || kk == 1 || kk == cfg.sample_size
        fprintf('  %d / %d: %s | %s | aggregate JSR %.2f dB\n', kk, cfg.sample_size, ...
            scenario.sample_id, GNSSLLM_sceneJammerTypeSummary(scenario), scenario.aggregate_jsr_dB);
    end
end

clear cleanupObj;
GNSSLLM_saveManifest(manifest, cfg);
fprintf('\nDone.\n');
fprintf('Labels:   %s\n', label_jsonl);
fprintf('Captions: %s\n', caption_jsonl);

%% ========================================================================
%% Local functions
%% ========================================================================

function cfg = GNSSLLM_defaultConfig()
    cfg.output_root = 'GNSS_interference_multi_test';
    cfg.jsr_values_dB = [15 18 21 24 28 31 34 37 39];
    cfg.samples_per_jsr = 1000;
    cfg.sample_size = numel(cfg.jsr_values_dB) * cfg.samples_per_jsr;
    cfg.prompt_for_sample_size = false;
    % cfg.random_seed = 20260715;

    cfg.duration_ms_candidates = [0.1 0.2 0.5 1.0];
    cfg.sample_rate_Hz_candidates_L1 = [40.92e6 61.38e6 81.84e6];
    cfg.sample_rate_Hz_candidates = [40.92e6 61.38e6 81.84e6];
    %cfg.sample_rate_Hz_candidates = [61.38e6];
    cfg.receiver_center_offset_Hz_range = [0 0];

    cfg.min_signal_types_per_sample = 1;
    cfg.max_signal_types_per_sample = 1;
    cfg.min_sats_per_signal_type = 4;
    cfg.max_sats_per_signal_type = 10;

    cfg.enabled_repo_signals = {'L5', 'E5A', 'E5B'}; % 2026-09-20: exclude L1 (1.023 Mcps).
    cfg.signal_catalog = GNSSLLM_signalCatalog();

    cfg.scene_cn0_range_dBHz = [40, 50];
    cfg.per_sat_cn0_jitter_dB = 2.0;
    cfg.doppler_range_Hz = [-6000, 6000];
    cfg.random_code_phase_samples = true;
    cfg.cn0_acq_doppler_step_Hz = 1000;
    cfg.cn0_acq_peak_exclusion_chips = 2;

    % FM (5/12) is intentionally excluded until its waveform is redesigned.
    

    cfg.enabled_jammer_type_codes = [1 2 3 4 7 10 11 13 14];
    cfg.min_jammers_per_interfered_sample = 2;
    cfg.max_jammers_per_interfered_sample = 3;
    cfg.require_distinct_jammer_types = true;
    cfg.exclusive_jammer_type_groups = { ...
        [3 7 14], ... % chirp-like: single, multi, triangular
        [2 11] ...    % continuous tone-like: single and multi-tone
        };
    cfg.max_interferences_per_exclusive_group = 1;
    cfg.target_frequency_center_px_range = [260 740];
    cfg.min_interference_center_separation_px = 0;

    cfg.no_jammer_probability = 0;
    cfg.jsr_range_dB = [25, 43];
    
    cfg.location_balance_enabled = true;
    cfg.location_regions = {'lower', 'center', 'upper'};

    cfg.save_raw_mat = false;
    cfg.generate_author_stft_bmp = true;
    cfg.image_method = 1;
    cfg.image_size_px = [512 512];
    cfg.image_resolution_dpi = 600;
end

function catalog = GNSSLLM_signalCatalog()
    catalog = GNSSLLM_signalDef('L1CA', 'GPS', 'L1', 'GPS L1 C/A', ...
        'DSSS BPSK(1)', 'L1_E1_B1', 1575.42e6, 1.023e6, 1023, 1, 32, false);
    %catalog(end+1) = GNSSLLM_signalDef('E1OS', 'Galileo', 'E1', 'Galileo E1 OS', ...
        %'DSSS CBOC/BOC composite', 'L1_E1_B1', 1575.42e6, 1.023e6, 4092, 4, 50, false);
    catalog(end+1) = GNSSLLM_signalDef('L5', 'GPS', 'L5', 'GPS L5', ...
        'DSSS I/Q BPSK(10)-like', 'L5_E5a_B2a', 1176.45e6, 10.23e6, 1023, 1, 32, false);
    catalog(end+1) = GNSSLLM_signalDef('E5A', 'Galileo', 'E5a', 'Galileo E5a', ...
        'DSSS I/Q BPSK(10)-like', 'L5_E5a_B2a', 1176.45e6, 10.23e6, 10230, 1, 50, false);
    catalog(end+1) = GNSSLLM_signalDef('E5B', 'Galileo', 'E5b', 'Galileo E5b', ...
        'DSSS I/Q BPSK(10)-like', 'E5b_B2b', 1207.14e6, 10.23e6, 10230, 1, 50, false);
    catalog(end+1) = GNSSLLM_signalDef('E5', 'Galileo', 'E5', 'Galileo E5 AltBOC-like composite', ...
        'DSSS AltBOC-like wideband composite', 'E5_AltBOC', 1191.795e6, 10.23e6, 10230, 1, 50, false);
end

function s = GNSSLLM_signalDef(repo_signal, constellation, frequency_label, signal_name, modulation, rf_group, carrier_Hz, chiprate_Hz, sf, period_ms, prn_max, has_secondary_code)
    s = struct('repo_signal', repo_signal, ...
        'constellation', constellation, ...
        'frequency_label', frequency_label, ...
        'signal_name', signal_name, ...
        'modulation', modulation, ...
        'rf_group', rf_group, ...
        'carrier_Hz', carrier_Hz, ...
        'chiprate_Hz', chiprate_Hz, ...
        'sf', sf, ...
        'period_ms', period_ms, ...
        'prn_min', 1, ...
        'prn_max', prn_max, ...
        'has_secondary_code', has_secondary_code);
end

function scenario = GNSSLLM_sampleScenario(cfg, kk)
    enabled = GNSSLLM_filterCatalog(cfg.signal_catalog, cfg.enabled_repo_signals);
    groups = unique({enabled.rf_group});
    rf_group = groups{randi(numel(groups))};
    receiver = GNSSLLM_sampleReceiver(cfg, rf_group);
    groupSignals = enabled(strcmp({enabled.rf_group}, rf_group));

    n_types = randi([cfg.min_signal_types_per_sample, cfg.max_signal_types_per_sample]);
    n_types = min(n_types, numel(groupSignals));
    sig_idx = randperm(numel(groupSignals), n_types);
    pickedSignals = groupSignals(sig_idx);

    scene_cn0 = cfg.scene_cn0_range_dBHz(1) + rand() * diff(cfg.scene_cn0_range_dBHz);

    gnss = struct([]);
    for ii = 1:numel(pickedSignals)
        sig = pickedSignals(ii);
        nsv = randi([cfg.min_sats_per_signal_type, cfg.max_sats_per_signal_type]);
        nsv = min(nsv, sig.prn_max - sig.prn_min + 1);
        prns = randperm(sig.prn_max - sig.prn_min + 1, nsv) + sig.prn_min - 1;

        sats = struct([]);
        for jj = 1:nsv
            sats(jj).prn = prns(jj);
            sats(jj).cn0_dBHz = scene_cn0 + cfg.per_sat_cn0_jitter_dB * randn(); 
            sats(jj).configured_doppler_Hz = cfg.doppler_range_Hz(1) + rand() * diff(cfg.doppler_range_Hz); 
            sats(jj).code_phase_samples = NaN; 
            sats(jj).code_phase_seconds = NaN; 
        end

        gnss(ii).constellation = sig.constellation;
        gnss(ii).frequency_label = sig.frequency_label;
        gnss(ii).signal_name = sig.signal_name;
        gnss(ii).repo_signal = sig.repo_signal;
        gnss(ii).modulation = sig.modulation;
        gnss(ii).carrier_Hz = sig.carrier_Hz;
        gnss(ii).chiprate_Hz = sig.chiprate_Hz;
        gnss(ii).rf_group = sig.rf_group;
        gnss(ii).satellites = sats;
    end

    jsr_idx = ceil(kk / cfg.samples_per_jsr);
    if jsr_idx < 1 || jsr_idx > numel(cfg.jsr_values_dB)
        error('Sample index %d exceeds the configured fixed JSR test grid.', kk);
    end
    test_jsr_group_dB = cfg.jsr_values_dB(jsr_idx);

    interferences = struct('type_code', {}, 'type_name', {}, 'present', {}, ...
        'jsr_dB', {}, 'target_frequency_region', {}, ...
        'target_frequency_center_px', {}, ...
        'applied_frequency_shift_Hz', {}, 'frequency_region', {}, ...
        'raw_jam_param', {}, 'label_parameters', {});
    aggregate_jsr_dB = NaN;
    if rand() < cfg.no_jammer_probability && any(cfg.enabled_jammer_type_codes == 1)
        % Keep an empty interference array for a clean negative sample.
    else
        nonzero = cfg.enabled_jammer_type_codes(cfg.enabled_jammer_type_codes ~= 1);
        max_count = min(cfg.max_jammers_per_interfered_sample, numel(nonzero));
        min_count = min(cfg.min_jammers_per_interfered_sample, max_count);
        if min_count < 1
            error('Multi-jammer generation requires at least one nonzero jammer type.');
        end
        jammer_count = randi([min_count, max_count]);

        selected_types = GNSSLLM_sampleJammerTypesWithGuards( ...
            nonzero, jammer_count, cfg);
        target_center_px = GNSSLLM_sampleSeparatedFrequencyTargets( ...
            cfg, jammer_count);

        component_linear_jsr = zeros(1, jammer_count);
        for jj = 1:jammer_count
            jam_type = selected_types(jj);
            jsr_dB = test_jsr_group_dB;
            location_region = GNSSLLM_frequencyPixelRegion(target_center_px(jj));
            interferences(jj) = struct( ...
                'type_code', jam_type, ...
                'type_name', GNSSLLM_jammerTypeName(jam_type), ...
                'present', true, ...
                'jsr_dB', jsr_dB, ...
                'target_frequency_region', location_region, ...
                'target_frequency_center_px', target_center_px(jj), ...
                'applied_frequency_shift_Hz', 0, ...
                'frequency_region', location_region, ...
                'raw_jam_param', [], ...
                'label_parameters', []);
            component_linear_jsr(jj) = 10^(jsr_dB / 10);
        end
        aggregate_jsr_dB = 10 * log10(sum(component_linear_jsr));
    end

    scenario = struct();
    scenario.sample_id = sprintf('sample_%06d', kk);
    scenario.rf_group = rf_group;
    scenario.receiver = receiver;
    scenario.sample_rate_Hz = receiver.sample_rate_Hz;
    scenario.duration_ms = receiver.duration_ms;
    scenario.total_samples = receiver.total_samples;
    scenario.scene_cn0_dBHz = scene_cn0;
    scenario.test_jsr_group_dB = test_jsr_group_dB;
    scenario.gnss = gnss;
    scenario.interferences = interferences;
    scenario.num_interferences = numel(interferences);
    scenario.interference_present = ~isempty(interferences);
    scenario.aggregate_jsr_dB = aggregate_jsr_dB;
end

function jam_types = GNSSLLM_sampleJammerTypesWithGuards(type_pool, jammer_count, cfg)
    type_pool = reshape(type_pool, 1, []);
    jam_types = [];
    attempts = 0;
    max_attempts = 500;

    while numel(jam_types) < jammer_count && attempts < max_attempts
        attempts = attempts + 1;
        candidates = type_pool;
        if cfg.require_distinct_jammer_types && ~isempty(jam_types)
            candidates = setdiff(candidates, jam_types, 'stable');
        end
        for gg = 1:numel(cfg.exclusive_jammer_type_groups)
            group_codes = cfg.exclusive_jammer_type_groups{gg};
            if sum(ismember(jam_types, group_codes)) >= ...
                    cfg.max_interferences_per_exclusive_group
                candidates = setdiff(candidates, group_codes, 'stable');
            end
        end
        if isempty(candidates)
            break;
        end
        jam_types(end+1) = candidates(randi(numel(candidates))); %#ok<AGROW>
    end

    if numel(jam_types) < jammer_count
        error('Cannot sample %d jammer types under the configured family guards.', jammer_count);
    end
end

function target_px = GNSSLLM_sampleSeparatedFrequencyTargets(cfg, target_count)
    target_range = cfg.target_frequency_center_px_range;
    min_sep_px = cfg.min_interference_center_separation_px;
    max_feasible_sep = diff(target_range) / max(1, target_count - 1);
    if min_sep_px > max_feasible_sep
        error('Cannot place %d interference centers with %.1f-pixel spacing.', ...
            target_count, min_sep_px);
    end

    target_px = NaN(1, target_count);
    for ii = 1:target_count
        accepted = false;
        for attempt = 1:500
            candidate = target_range(1) + rand() * diff(target_range);
            if ii == 1 || all(abs(candidate - target_px(1:ii-1)) >= min_sep_px)
                target_px(ii) = candidate;
                accepted = true;
                break;
            end
        end
        if ~accepted
            centers = linspace(target_range(1), target_range(2), target_count);
            target_px = centers(randperm(target_count));
            return;
        end
    end
end

function region = GNSSLLM_frequencyPixelRegion(x)
    if x < 430
        region = 'lower';
    elseif x > 570
        region = 'upper';
    else
        region = 'center';
    end
end

function receiver = GNSSLLM_sampleReceiver(cfg, rf_group)
    if strcmp(rf_group, 'L1_E1_B1')
        fs_candidates = cfg.sample_rate_Hz_candidates_L1;
    else
        fs_candidates = cfg.sample_rate_Hz_candidates;
    end
    fs = fs_candidates(randi(numel(fs_candidates)));
    dur_ms = cfg.duration_ms_candidates(randi(numel(cfg.duration_ms_candidates)));
    center_Hz = GNSSLLM_rfGroupCenterHz(rf_group);
    if any(cfg.receiver_center_offset_Hz_range ~= 0)
        center_Hz = center_Hz + cfg.receiver_center_offset_Hz_range(1) + rand() * diff(cfg.receiver_center_offset_Hz_range);
    end
    total_samples = round(fs * dur_ms * 1e-3);

    receiver = struct();
    receiver.rf_group = rf_group;
    receiver.center_frequency_Hz = center_Hz;
    receiver.sample_rate_Hz = fs;
    receiver.duration_ms = dur_ms;
    receiver.duration_s = dur_ms * 1e-3;
    receiver.total_samples = total_samples;
    receiver.baseband_frequency_span_Hz = [-fs/2, fs/2];
    receiver.frequency_axis_reference = 'baseband offsets relative to receiver center frequency';
end

function center_Hz = GNSSLLM_rfGroupCenterHz(rf_group)
    switch rf_group
        case 'L1_E1_B1'
            center_Hz = 1575.42e6;
        case 'L5_E5a_B2a'
            center_Hz = 1176.45e6;
        case 'E5b_B2b'
            center_Hz = 1207.14e6;
        case 'E5_AltBOC'
            center_Hz = 1191.795e6;
        case 'L2'
            center_Hz = 1227.60e6;
        otherwise
            error('Unknown RF group center frequency for %s', rf_group);
    end
end

function enabled = GNSSLLM_filterCatalog(catalog, enabledSignals)
    keep = false(1, numel(catalog));
    for ii = 1:numel(catalog)
        keep(ii) = any(strcmp(catalog(ii).repo_signal, enabledSignals));
    end
    enabled = catalog(keep);
    if isempty(enabled)
        error('No enabled signals are available in the signal catalog.');
    end
end

function [rx_iq, gnss_iq, jammer_iq, scenario] = GNSSLLM_generateSample(scenario, cfg, Option, ParamGNSS_base, ParamJam_base, ParamSim_base)
    scene_N = scenario.total_samples;
    gnss_iq = complex(zeros(scene_N, 1));

    for ii = 1:numel(scenario.gnss)
        sig = GNSSLLM_getSignalInfo(cfg.signal_catalog, scenario.gnss(ii).repo_signal);
        for jj = 1:numel(scenario.gnss(ii).satellites)
            prn = scenario.gnss(ii).satellites(jj).prn;
            doppler = scenario.gnss(ii).satellites(jj).configured_doppler_Hz;

            [sat_iq, used] = GNSSLLM_generateOneSatellite( ...
                ParamGNSS_base, ParamJam_base, ParamSim_base, Option, sig, prn, doppler, scenario, cfg);
            sat_iq = GNSSLLM_matchLength(sat_iq(:), scene_N);

            if cfg.random_code_phase_samples
                delay_samples = randi([0, scene_N-1]);
                sat_iq = circshift(sat_iq, delay_samples);
            else
                delay_samples = 0;
            end

            scenario.gnss(ii).satellites(jj).code_phase_samples = delay_samples;
            scenario.gnss(ii).satellites(jj).code_phase_seconds = delay_samples / scenario.sample_rate_Hz;
            scenario.gnss(ii).satellites(jj).configured_n_periods = used.n_periods;
            scenario.gnss(ii).satellites(jj).configured_total_samples = used.total_samples;

            gnss_iq = gnss_iq + sat_iq;
        end
    end

    refSig = GNSSLLM_getSignalInfo(cfg.signal_catalog, scenario.gnss(1).repo_signal);
    jammer_iq = complex(zeros(scene_N, 1));
    for ii = 1:scenario.num_interferences
        component_scenario = scenario;
        component_scenario.interference = scenario.interferences(ii);
        [component_iq, jam_meta] = GNSSLLM_generateJammer( ...
            ParamGNSS_base, ParamJam_base, ParamSim_base, Option, refSig, component_scenario, cfg);
        component_iq = GNSSLLM_matchLength(component_iq(:), scene_N);
        jammer_iq = jammer_iq + component_iq;

        meta_fields = fieldnames(jam_meta);
        for jj = 1:numel(meta_fields)
            field_name = meta_fields{jj};
            scenario.interferences(ii).(field_name) = jam_meta.(field_name);
        end
    end
    GNSSLLM_validateInterferenceSeparation(scenario.interferences, cfg);

    ParamGNSS_noise = ParamGNSS_base;
    ParamGNSS_noise.CNR_dBHz = scenario.scene_cn0_dBHz;
    ParamGNSS_noise.CNR_dBHz_Length = 1;
    ParamGNSS_noise.GNSS_Band = {refSig.repo_signal};
    ParamGNSS_noise.SF = refSig.sf;
    ParamGNSS_noise.ChipRate_Hz = refSig.chiprate_Hz;
    ParamGNSS_noise.CarrierFrequencyGNSS_Hz = refSig.carrier_Hz;

    ParamSim_noise = ParamSim_base;
    ParamSim_noise.Fs = scenario.sample_rate_Hz;
    ParamSim_noise.TotalSamples = scene_N;
    % Fct_add_awgn assumes Ns*SF samples per millisecond. Recompute the
    % effective Ns after overriding Fs so C/N0 maps to per-sample SNR as
    % C/N0 - 10*log10(Fs), consistently across L1/E1/E5 signal families.
    ParamSim_noise.Ns = ParamSim_noise.Fs / ...
        (1e3 * ParamGNSS_noise.SF(1));

    [rx_iq, ~] = Fct_add_awgn(reshape(gnss_iq, 1, []), ParamGNSS_noise, ParamSim_noise, scenario.scene_cn0_dBHz, 1);
    rx_iq = GNSSLLM_matchLength(rx_iq(:), scene_N);

    rx_iq = rx_iq + jammer_iq;
    [estimated_scene_cn0_dBHz, cn0_meta] = GNSSLLM_estimateCn0AfterAcquisition(rx_iq, scenario, cfg);
    scenario.estimated_scene_cn0_dBHz = estimated_scene_cn0_dBHz;
    scenario.cn0_estimation = cn0_meta;
    scenario.noise = struct('model', 'AWGN', ...
        'true_scene_cn0_dBHz', scenario.scene_cn0_dBHz);

end

function GNSSLLM_validateInterferenceSeparation(interferences, cfg)
    if numel(interferences) < 2
        return;
    end
    centers_px = [interferences.target_frequency_center_px];
    for ii = 1:numel(centers_px)-1
        for jj = ii+1:numel(centers_px)
            if abs(centers_px(ii) - centers_px(jj)) + 1e-9 < ...
                    cfg.min_interference_center_separation_px
                error('Actual interference centers are only %.2f pixels apart; minimum is %.2f.', ...
                    abs(centers_px(ii) - centers_px(jj)), ...
                    cfg.min_interference_center_separation_px);
            end
        end
    end
end

function [cn0_dBHz, meta] = GNSSLLM_estimateCn0AfterAcquisition(rx_iq, scenario, cfg)
    meta = struct('method', 'receiver-style acquisition correlation peak over noise floor', ...
        'estimated_scene_cn0_dBHz', NaN, ...
        'true_scene_cn0_dBHz', scenario.scene_cn0_dBHz, ...
        'reference_signal', '', ...
        'reference_prn', NaN, ...
        'estimated_doppler_Hz', NaN, ...
        'estimated_code_phase_samples', NaN, ...
        'peak_metric', NaN, ...
        'noise_floor_metric', NaN, ...
        'integration_time_s', scenario.receiver.duration_s);

    rx = reshape(rx_iq, 1, []);
    if isempty(rx) || ~isfinite(mean(abs(rx).^2))
        cn0_dBHz = NaN;
        return
    end

    sig = GNSSLLM_getSignalInfo(cfg.signal_catalog, scenario.gnss(1).repo_signal);
    sat = scenario.gnss(1).satellites(1);
    fs = scenario.sample_rate_Hz;
    nPeriods = max(scenario.duration_ms / sig.period_ms, eps);
    [I, Q] = GNSSsignalgen(sat.prn, sig.repo_signal, fs, nPeriods);
    local_code = GNSSLLM_matchLength((I + 1j*Q).', numel(rx)).';

    t = (0:numel(rx)-1) / fs;
    doppler_step = cfg.cn0_acq_doppler_step_Hz;
    doppler_bins = cfg.doppler_range_Hz(1):doppler_step:cfg.doppler_range_Hz(2);
    if isempty(doppler_bins)
        doppler_bins = 0;
    end

    code_fft = fft(local_code);
    best_metric = [];
    best_peak = -Inf;
    best_doppler = NaN;
    best_code_phase = NaN;
    for doppler_Hz = doppler_bins
        wiped = rx .* exp(1i*2*pi*doppler_Hz*t);
        corr_vec = ifft(fft(wiped) .* conj(code_fft));
        metric = abs(corr_vec).^2;
        [peak_val, peak_idx] = max(metric);
        if peak_val > best_peak
            best_peak = peak_val;
            best_metric = metric;
            best_doppler = doppler_Hz;
            best_code_phase = peak_idx - 1;
        end
    end

    if isempty(best_metric) || best_peak <= 0 || ~isfinite(best_peak)
        cn0_dBHz = NaN;
        return
    end

    chip_samples = max(1, round(fs / sig.chiprate_Hz));
    exclude = max(10, round(cfg.cn0_acq_peak_exclusion_chips * chip_samples));
    noise_metric = best_metric;
    lo = max(1, best_code_phase + 1 - exclude);
    hi = min(numel(noise_metric), best_code_phase + 1 + exclude);
    noise_metric(lo:hi) = NaN;
    noise_floor = mean(noise_metric, 'omitnan');

    if noise_floor <= 0 || ~isfinite(noise_floor)
        cn0_dBHz = NaN;
        return
    end

    snr_dB = 10*log10(best_peak / noise_floor);
    cn0_dBHz = snr_dB + 10*log10(1 / scenario.receiver.duration_s);

    meta.estimated_scene_cn0_dBHz = cn0_dBHz;
    meta.reference_signal = sig.repo_signal;
    meta.reference_prn = sat.prn;
    meta.estimated_doppler_Hz = best_doppler;
    meta.estimated_code_phase_samples = best_code_phase;
    meta.peak_metric = best_peak;
    meta.noise_floor_metric = noise_floor;
end

function [sat_iq, used] = GNSSLLM_generateOneSatellite(ParamGNSS_base, ParamJam_base, ParamSim_base, Option, sig, prn, requestedDoppler_Hz, scenario, cfg)
    ParamGNSS = ParamGNSS_base;
    ParamGNSS.GNSS_Band = {sig.repo_signal};
    ParamGNSS.GNSS_Signals_Length = 1;
    ParamGNSS.GNSS_signals_Length = 1;
    ParamGNSS.SV_Length = 1;
    ParamGNSS.SV_Number = prn;
    ParamGNSS.CNR_dBHz = mean(cfg.scene_cn0_range_dBHz);
    ParamGNSS.CNR_dBHz_Length = 1;
    ParamGNSS.CarrierFrequencyGNSS_Hz = sig.carrier_Hz;
    ParamGNSS.SF = sig.sf;
    ParamGNSS.ChipRate_Hz = sig.chiprate_Hz;

    ParamSim = ParamSim_base;
    ParamSim.Fs = scenario.sample_rate_Hz;
    ParamSim.Nc = scenario.duration_ms / sig.period_ms;  
    ParamSim.SamplesPerms = round(ParamSim.Fs * sig.period_ms * 1e-3);
    ParamSim.TotalSamples = scenario.total_samples;

    ParamJam = ParamJam_base;
    ParamJam.JammerCarrierFreq_Hz = ParamGNSS.CarrierFrequencyGNSS_Hz;
    ParamJam.Jammers_ON = 1;

    ParamChannel = Fct_Channel_parameters(ParamGNSS, ParamJam);
    ParamChannel.Max_Doppler_S2A(1) = requestedDoppler_Hz;
    ParamChannel.FDest(1) = requestedDoppler_Hz;

    Channel = Fct_Channel_Gen(ParamChannel, ParamGNSS, ParamJam, ParamSim, 1, Option);

    [I, Q] = GNSSsignalgen(prn, sig.repo_signal, ParamSim.Fs, ParamSim.Nc);
    baseband = (I(1:ParamSim.TotalSamples) + 1j * Q(1:ParamSim.TotalSamples)).';
    signal_duration_ms = ParamSim.TotalSamples / ParamSim.Fs * 1e3;
    sat_iq = Fct_add_ch_to_inputsig(baseband, Channel.Alpha_chS2A, Channel.DelS2A, ...
        ParamChannel.Max_Doppler_S2A(1), signal_duration_ms);
    sat_iq = sat_iq(:);

    used = struct('ParamGNSS', ParamGNSS, 'ParamSim', ParamSim, ...
        'ParamChannel', ParamChannel, 'Channel', Channel, ...
        'n_periods', ParamSim.Nc, 'total_samples', ParamSim.TotalSamples);
end

function [jammer_iq, jam_meta] = GNSSLLM_generateJammer(ParamGNSS_base, ParamJam_base, ParamSim_base, Option, refSig, scenario, cfg)
    ParamGNSS = ParamGNSS_base;
    ParamGNSS.GNSS_Band = {refSig.repo_signal};
    ParamGNSS.GNSS_Signals_Length = 1;
    ParamGNSS.GNSS_signals_Length = 1;
    ParamGNSS.SV_Length = 1;
    ParamGNSS.SV_Number = 1;
    ParamGNSS.CarrierFrequencyGNSS_Hz = refSig.carrier_Hz;
    ParamGNSS.SF = refSig.sf;
    ParamGNSS.ChipRate_Hz = refSig.chiprate_Hz;

    ParamSim = ParamSim_base;
    ParamSim.Fs = scenario.sample_rate_Hz;
    ParamSim.Nc = scenario.duration_ms / refSig.period_ms;
    ParamSim.SamplesPerms = round(ParamSim.Fs * refSig.period_ms * 1e-3);
    ParamSim.TotalSamples = scenario.total_samples;

    ParamJam = ParamJam_base;
    ParamJam.JSR_dB_Vec = scenario.interference.jsr_dB;
    ParamJam.JSR_dB_Length = 1;
    ParamJam.Jam_type_Vec = scenario.interference.type_code;
    ParamJam.Jammers_Length = 1;
    ParamJam.Jammers_ON = 1;
    ParamJam.JammerCarrierFreq_Hz = refSig.carrier_Hz;

    ParamChannel = Fct_Channel_parameters(ParamGNSS, ParamJam);
    Channel = Fct_Channel_Gen(ParamChannel, ParamGNSS, ParamJam, ParamSim, 1, Option);

    jam_type = scenario.interference.type_code;

    if ismember(jam_type, [13 14 15])
        jam_param = GNSSLLM_pulseJammerParamInitRand( ...
            jam_type, ParamChannel.Max_Doppler_G2A, ParamSim.Fs, ParamSim.TotalSamples);
        [jammer_iq, jam_param] = GNSSLLM_generatePulseJammerWithChannel( ...
            ParamJam, ParamSim, ParamChannel, Channel, jam_param, 1, jam_type, 1);
    else
        jam_param = GNSSLLM_jammerParamInit0714( ...
            jam_type, ParamChannel.Max_Doppler_G2A, 1, ParamSim.Fs, ParamSim.TotalSamples);
        jammer_iq = GNSSLLM_generateJammerWithChannel0714( ...
            ParamJam, ParamSim, ParamChannel, Channel, jam_param, 1, jam_type, 1);
    end
    label_parameters = GNSSLLM_decodeJammerParams(jam_type, jam_param, scenario.interference.jsr_dB, ParamSim.Fs, ParamSim.TotalSamples);
    
    if isfield(cfg, 'location_balance_enabled') && cfg.location_balance_enabled && jam_type ~= 1
        target_request = scenario.interference.target_frequency_region;
        if isfield(scenario.interference, 'target_frequency_center_px')
            target_request = scenario.interference.target_frequency_center_px;
        end
        [jammer_iq, label_parameters, shift_meta] = GNSSLLM_shiftJammerToFrequencyRegion( ...
            jammer_iq, label_parameters, target_request, ParamSim.Fs);
    else
        shift_meta = struct('applied_frequency_shift_Hz', 0, ...
            'target_frequency_region', scenario.interference.target_frequency_region, ...
            'frequency_region', scenario.interference.target_frequency_region, ...
            'target_frequency_center_px', scenario.interference.target_frequency_center_px);
    end

    jam_meta = struct();
    jam_meta.raw_jam_param = GNSSLLM_cellToJsonable(jam_param);
    jam_meta.applied_frequency_shift_Hz = shift_meta.applied_frequency_shift_Hz;
    jam_meta.target_frequency_region = shift_meta.target_frequency_region;
    jam_meta.target_frequency_center_px = shift_meta.target_frequency_center_px;
    jam_meta.frequency_region = shift_meta.frequency_region;
    jam_meta.label_parameters = label_parameters;
    jam_meta.label_parameters = GNSSLLM_addReceiverReferencedFrequencies(jam_meta.label_parameters, scenario.receiver);
    jam_meta.jammer_channel_summary = GNSSLLM_channelSummary(Channel, ParamChannel);
    jam_meta.jammer_reference_signal = refSig.repo_signal;
    jam_meta.reference_rf_group = scenario.rf_group;
end

function jam_param = GNSSLLM_jammerParamInit0714(jam_type, maxDoppler_Hz, gnssband, fs, total_samples)
    if numel(maxDoppler_Hz) >= gnssband
        f_IF_Hz = maxDoppler_Hz(gnssband);
    else
        f_IF_Hz = maxDoppler_Hz(1);
    end
    duration_s = total_samples / fs;

    switch jam_type
        case 1
            jam_param = {NaN};

        case 2  % single CW
            fc_Hz = (0.1 + 9.9 * rand()) * 1e6;
            jam_param = {fc_Hz, 1};

        case 3  % resolvable periodic sawtooth chirp
            sweep_bw_Hz = (6 + 12 * rand()) * 1e6;
            sweep_period_s = (20 + 40 * rand()) * 1e-6;
            upchirp_true = randi([0 1], 1, 1);
            jam_param = {sweep_bw_Hz, sweep_period_s, upchirp_true, 0, f_IF_Hz};

        case 4  % 2-4 frequency levels and only 3-6 visible hop segments
            num_slots = randi([3 6], 1, 1);
            num_freqs = randi([2 min(4, num_slots)], 1, 1);
            hop_freq_Hz = GNSSLLM_pickSeparatedFrequencies(num_freqs, -10e6, 10e6, 1.5e6);
            hop_ampl = ones(1, num_freqs);
            dwell_samples = ceil(total_samples / num_slots);
            dwell_s = dwell_samples / fs;

            hop_seq = randperm(num_freqs);
            while numel(hop_seq) < num_slots
                next_idx = randi(num_freqs, 1, 1);
                if next_idx ~= hop_seq(end)
                    hop_seq(end+1) = next_idx; %#ok<AGROW>
                end
            end
            hop_seq = hop_seq(1:num_slots);
            jam_param = {hop_freq_Hz, hop_ampl, dwell_s, hop_seq, 2*pi*rand(), f_IF_Hz};

        case 6  % exactly two equal-power chirps: one up and one down
            sweep_bw_Hz = (8 + 8 * rand()) * 1e6;
            sweep_period_s = (25 + 35 * rand()) * 1e-6;
            jam_param = {[sweep_bw_Hz sweep_bw_Hz], ...
                [sweep_period_s sweep_period_s], [1 0], [0 0], ...
                [f_IF_Hz f_IF_Hz], [1 1]};

        case 7  % 2-4 separated chirp components; never overlaps dual-chirp taxonomy
            num_chirps = randi([2 4], 1, 1);
            sweep_bw_Hz = (4 + 2 * rand(1, num_chirps)) * 1e6;
            sweep_period_s = (25 + 45 * rand(1, num_chirps)) * 1e-6;
            directions = randi([0 1], 1, num_chirps);
            directions(1) = 0;
            directions(2) = 1;
            %center_spacing_Hz = 8e6;
            %center_offsets_Hz = GNSSLLM_pickSeparatedFrequencies(num_chirps, -8e6, 8e6, 3e6);
            center_spacing_Hz = 8e6;
            center_offsets_Hz = ...
                ((0:num_chirps-1) - (num_chirps-1)/2) * center_spacing_Hz;

            
            center_offsets_Hz = center_offsets_Hz + ...
                (rand(1, num_chirps) - 0.5) * 0.4e6;
            center_offsets_Hz = sort(center_offsets_Hz);


            jam_param = {sweep_bw_Hz, sweep_period_s, directions, ...
                zeros(1, num_chirps), f_IF_Hz + center_offsets_Hz, ones(1, num_chirps)};

        case 9  % DME-like Gaussian pulse pairs with random time location
            pulse_width_s = (3.0 + rand()) * 1e-6;
            pair_spacing_s = 12e-6;
            max_pairs = min(3, max(1, floor(duration_s / (3 * pair_spacing_s))));
            num_pairs = randi([1 max_pairs], 1, 1);
            first_pulse_times_s = GNSSLLM_spreadEventTimes( ...
                num_pairs, 2*pulse_width_s, duration_s-pair_spacing_s-2*pulse_width_s);
            jam_param = {pulse_width_s, pair_spacing_s, first_pulse_times_s, f_IF_Hz, num_pairs};

        case 10  % requested two-sided narrowband-noise bandwidth: 1 to 3.0 MHz
            jam_param = {(1000 + (2000 - 500) * rand()) * 1e3};

        case 11  % resolvable multi-CW tones
            num_tones = randi([2 4], 1, 1);
            tone_freq_Hz = GNSSLLM_pickSeparatedFrequencies(num_tones, -10e6, 10e6, 1.5e6);
            jam_param = {tone_freq_Hz, ones(1, num_tones)};


        otherwise
            error('Unsupported 0714 jammer type: %d', jam_type);
    end
end

function jammer_iq = GNSSLLM_generateJammerWithChannel0714(ParamJam, ParamSim, ParamChannel, Channel, jam_param, jJSR, jam_type, gnssband)
    total_samples = ParamSim.TotalSamples(gnssband);
    fs = ParamSim.Fs;
    t = (0:total_samples-1) / fs;

    if jam_type == 1
        jammer_iq = complex(zeros(total_samples, 1));
        return;
    end

    switch jam_type
        case {2, 11}
            tone_freq_Hz = reshape(jam_param{1}, 1, []);
            tone_ampl = reshape(jam_param{2}, 1, []);
            tone_ampl = tone_ampl / tone_ampl(1);
            Interf_sign = complex(zeros(1, total_samples));
            for ii = 1:numel(tone_freq_Hz)
                Interf_sign = Interf_sign + tone_ampl(ii) * exp(1j*2*pi*tone_freq_Hz(ii)*t);
            end

        case 3
            Interf_sign = GNSSLLM_periodicChirp0714(t, fs, jam_param{1}, ...
                jam_param{2}, jam_param{3}, jam_param{4}, jam_param{5});

        case 4
            hop_freq_Hz = reshape(jam_param{1}, 1, []);
            hop_ampl = reshape(jam_param{2}, 1, []);
            dwell_samples = max(1, round(jam_param{3} * fs));
            hop_seq = reshape(jam_param{4}, 1, []);
            phi0 = jam_param{5};
            f_IF_Hz = jam_param{6};
            num_slots = ceil(total_samples / dwell_samples);
            hop_seq = repmat(hop_seq, 1, ceil(num_slots / numel(hop_seq)));
            hop_seq = hop_seq(1:num_slots);
            f_inst = zeros(1, total_samples);
            a_inst = zeros(1, total_samples);
            for ii = 1:num_slots
                idx0 = (ii-1)*dwell_samples + 1;
                idx1 = min(ii*dwell_samples, total_samples);
                freq_idx = hop_seq(ii);
                f_inst(idx0:idx1) = f_IF_Hz + hop_freq_Hz(freq_idx);
                a_inst(idx0:idx1) = hop_ampl(freq_idx);
            end
            phase = phi0 + 2*pi*cumsum([0 f_inst(1:end-1)]) / fs;
            Interf_sign = a_inst .* exp(1j*phase);

        case {6, 7}
            sweep_bw_Hz = reshape(jam_param{1}, 1, []);
            sweep_period_s = reshape(jam_param{2}, 1, []);
            directions = reshape(jam_param{3}, 1, []);
            phi0 = reshape(jam_param{4}, 1, []);
            f_IF_Hz = reshape(jam_param{5}, 1, []);
            amplitudes = reshape(jam_param{6}, 1, []);
            Interf_sign = complex(zeros(1, total_samples));
            for ii = 1:numel(amplitudes)
                component = GNSSLLM_periodicChirp0714(t, fs, sweep_bw_Hz(ii), ...
                    sweep_period_s(ii), directions(ii), phi0(ii), f_IF_Hz(ii));
                Interf_sign = Interf_sign + amplitudes(ii) * component;
            end

        case 9
            pulse_width_s = jam_param{1};
            pair_spacing_s = jam_param{2};
            first_times_s = reshape(jam_param{3}, 1, []);
            f_IF_Hz = jam_param{4};
            sigma_s = pulse_width_s / 2.355;
            envelope = zeros(size(t));
            for ii = 1:numel(first_times_s)
                envelope = envelope + exp(-0.5*((t-first_times_s(ii))/sigma_s).^2);
                envelope = envelope + exp(-0.5*((t-first_times_s(ii)-pair_spacing_s)/sigma_s).^2);
            end
            Interf_sign = envelope .* exp(1j*2*pi*f_IF_Hz*t);

        case 10
            Interf_sign = GNSSLLM_generateNarrowbandNoise0714( ...
                fs, total_samples, jam_param{1});

        otherwise
            error('Unsupported 0714 waveform type: %d', jam_type);
    end

    duration_ms = total_samples / fs * 1e3;
    jammer_iq = Fct_add_ch_to_inputsig(Interf_sign, Channel.Alpha_chG2A, ...
        Channel.DelG2A, ParamChannel.Max_Doppler_G2A(gnssband), duration_ms);
    jammer_iq = sqrt(10.^(ParamJam.JSR_dB_Vec(jJSR)/10)) * jammer_iq;
    jammer_iq = jammer_iq(:);
end

function y = GNSSLLM_periodicChirp0714(t, fs, sweep_bw_Hz, sweep_period_s, upchirp_true, phi0, f_IF_Hz)
    u = mod(t, sweep_period_s) / sweep_period_s;
    f_rel_Hz = -sweep_bw_Hz/2 + sweep_bw_Hz*u;
    if ~upchirp_true
        f_rel_Hz = -f_rel_Hz;
    end
    f_inst_Hz = f_IF_Hz + f_rel_Hz;
    phase = phi0 + 2*pi*cumsum([0 f_inst_Hz(1:end-1)]) / fs;
    y = exp(1j*phase);
end

function y = GNSSLLM_generateNarrowbandNoise0714(fs, total_samples, bandwidth_Hz)
    % Populate only the requested DFT band to avoid the old sinc-FIR comb response.
    bin_width_Hz = fs / total_samples;
    bandwidth_Hz = max(bin_width_Hz, min(bandwidth_Hz, 0.9 * fs));
    frequency_Hz = ((0:total_samples-1) - floor(total_samples/2)) * bin_width_Hz;
    in_band = abs(frequency_Hz) <= bandwidth_Hz / 2;

    spectrum = complex(zeros(1, total_samples));
    spectrum(in_band) = (randn(1, nnz(in_band)) + ...
        1j * randn(1, nnz(in_band))) / sqrt(2);
    y = ifft(ifftshift(spectrum));
    y = y / sqrt(mean(abs(y).^2) + eps);
end

function freqs_Hz = GNSSLLM_pickSeparatedFrequencies(count, fmin_Hz, fmax_Hz, min_sep_Hz)
    grid_Hz = fmin_Hz:min_sep_Hz:fmax_Hz;
    if numel(grid_Hz) < count
        error('Frequency grid cannot provide %d separated values.', count);
    end
    idx = randperm(numel(grid_Hz), count);
    freqs_Hz = sort(grid_Hz(idx));
end

function times_s = GNSSLLM_spreadEventTimes(count, tmin_s, tmax_s)
    if tmax_s <= tmin_s
        times_s = max(0, tmin_s);
        return;
    end
    if count == 1
        times_s = tmin_s + rand()*(tmax_s-tmin_s);
        return;
    end
    edges = linspace(tmin_s, tmax_s, count+2);
    times_s = edges(2:end-1);
    spacing_s = (tmax_s-tmin_s)/(count+1);
    times_s = times_s + (rand(size(times_s))-0.5) * 0.4 * spacing_s;
    times_s = sort(max(tmin_s, min(tmax_s, times_s)));
end

function jam_param = GNSSLLM_pulseJammerParamInitRand(jam_type, maxDoppler_Hz, fs, total_samples)
    if numel(maxDoppler_Hz) > 1
        f_IF_Hz = maxDoppler_Hz(1);
    else
        f_IF_Hz = maxDoppler_Hz;
    end

    duration_s = total_samples / fs;

    switch jam_type
        case 13  % pulse train, periodic or random timing
            if rand() < 0.5
                pulse_pattern = 'periodic';
                pulse_width_s = (0.35 + 0.20 * rand()) * 1e-6; % 0.10 to 0.45 us
                pri_s = (rand() * 28 + 32) * 1e-6;             % 12 to 60 us
                pri_s = max(pri_s, 12 * pulse_width_s);
                start_delay_s = pulse_width_s/2 + rand() * max(eps, pri_s-pulse_width_s/2);
                requested_num_pulses = [];
            else
                pulse_pattern = 'random';
                pulse_width_s = (0.35 + 0.20 * rand()) * 1e-6; % 0.10 to 0.50 us
                pri_s = [];
                start_delay_s = [];
                requested_num_pulses = randi([3 12], 1, 1);
            end
            pulse_times_s = [];
            effective_bw_Hz = min(8e6, max(1e6, 2 / pulse_width_s));
            jam_param = {pulse_width_s, pulse_pattern, pri_s, start_delay_s, ...
                requested_num_pulses, pulse_times_s, f_IF_Hz, effective_bw_Hz};

        case 14  % triangular chirp
            sweep_bw_Hz = (rand() * 9 + 7) * 1e6;          % 7 to 16 MHz
            sweep_period_s = (rand() * 20 + 40) * 1e-6;    % 40 to 60 us
            initial_phase_rad = 0;
            jam_param = {sweep_bw_Hz, sweep_period_s, f_IF_Hz, initial_phase_rad};

        case 15  % pulsed chirp with an STFT-resolvable intra-pulse sweep
            sweep_bw_Hz = (rand() * 8 + 6) * 1e6;          % 6 to 14 MHz
            pulse_width_s = (rand() * 12 + 8) * 1e-6;      % 8 to 20 us
            pri_s = (rand() * 55 + 35) * 1e-6;             % 35 to 90 us
            pri_s = max(pri_s, 2.5 * pulse_width_s);
            upchirp_true = randi([0 1], 1, 1);
            latest_start_s = max(pulse_width_s/2, min(pri_s, duration_s-pulse_width_s/2));
            start_delay_s = pulse_width_s/2 + rand() * max(eps, latest_start_s-pulse_width_s/2);
            jam_param = {sweep_bw_Hz, pulse_width_s, pri_s, upchirp_true, ...
                f_IF_Hz, start_delay_s, []};

        otherwise
            error('Unsupported pulse-extra jammer type: %d', jam_type);
    end
end

function [jammer_iq, jam_param] = GNSSLLM_generatePulseJammerWithChannel(ParamJam, ParamSim, ParamChannel, Channel, jam_param, jJSR, jam_type, gnssband)
    total_samples = ParamSim.TotalSamples(gnssband);
    fs = ParamSim.Fs;
    t = (0:total_samples-1) / fs;

    switch jam_type
        case 13
            pulse_width_s = jam_param{1};
            pulse_pattern = jam_param{2};
            f_IF_Hz = jam_param{7};
            if strcmp(pulse_pattern, 'periodic')
                pri_s = jam_param{3};
                start_delay_s = jam_param{4};
                pulse_centers_s = start_delay_s:pri_s:t(end);
            else
                requested_num_pulses = jam_param{5};
                min_separation_s = max(8 * pulse_width_s, 8e-6);
                pulse_centers_s = GNSSLLM_randomPulseCenters(t(end), requested_num_pulses, min_separation_s);
                jam_param{5} = numel(pulse_centers_s);
            end
            jam_param{6} = pulse_centers_s;
            base = GNSSLLM_gaussianPulseEnvelope(t, pulse_centers_s, pulse_width_s);
            Interf_sign = base .* exp(1j * 2*pi*f_IF_Hz*t);

        case 14
            sweep_bw_Hz = jam_param{1};
            sweep_period_s = jam_param{2};
            f_IF_Hz = jam_param{3};
            initial_phase_rad = jam_param{4};
            Interf_sign = GNSSLLM_triangularChirpWaveform(t, sweep_bw_Hz, sweep_period_s, f_IF_Hz, initial_phase_rad);

        case 15
            sweep_bw_Hz = jam_param{1};
            pulse_width_s = jam_param{2};
            pri_s = jam_param{3};
            upchirp_true = jam_param{4};
            f_IF_Hz = jam_param{5};
            start_delay_s = jam_param{6};
            pulse_centers_s = start_delay_s:pri_s:t(end);
            jam_param{7} = pulse_centers_s;
            Interf_sign = GNSSLLM_pulsedChirpWaveform(t, pulse_centers_s, pulse_width_s, sweep_bw_Hz, upchirp_true, f_IF_Hz);

        otherwise
            error('Unsupported pulse-extra jammer type: %d', jam_type);
    end

    Interf_sign = Interf_sign ./ sqrt(mean(abs(Interf_sign).^2) + eps);

    duration_ms = total_samples / fs * 1e3;
    [jammer_iq] = Fct_add_ch_to_inputsig(Interf_sign, Channel.Alpha_chG2A, Channel.DelG2A, ...
        ParamChannel.Max_Doppler_G2A(gnssband), duration_ms);
    jam_ampl = sqrt(10.^(ParamJam.JSR_dB_Vec(jJSR) / 10));
    jammer_iq = jam_ampl * jammer_iq;
    jammer_iq = jammer_iq(:);
end

function centers_s = GNSSLLM_randomPulseCenters(duration_s, requested_count, min_separation_s)
    max_count = max(1, floor(duration_s / min_separation_s));
    count = min(requested_count, max_count);
    centers_s = [];
    attempts = 0;
    max_attempts = 300;

    while numel(centers_s) < count && attempts < max_attempts
        candidate = rand() * duration_s;
        if isempty(centers_s) || all(abs(candidate - centers_s) >= min_separation_s)
            centers_s(end+1) = candidate; 
        end
        attempts = attempts + 1;
    end

    if numel(centers_s) < count
        centers_s = linspace(0.1 * duration_s, 0.9 * duration_s, count);
        centers_s = centers_s + (rand(size(centers_s)) - 0.5) * min(0.2 * min_separation_s, 0.05 * duration_s);
        centers_s = max(0, min(duration_s, centers_s));
    end

    centers_s = sort(centers_s);
end

function env = GNSSLLM_gaussianPulseEnvelope(t, pulse_centers_s, pulse_width_s)
    sigma = pulse_width_s / 2.355;
    env = zeros(size(t));
    for ii = 1:numel(pulse_centers_s)
        env = env + exp(-0.5 * ((t - pulse_centers_s(ii)) / sigma).^2);
    end
end

function y = GNSSLLM_triangularChirpWaveform(t, sweep_bw_Hz, sweep_period_s, f_IF_Hz, initial_phase_rad)
    u = mod(t, sweep_period_s) / sweep_period_s;
    tri = 1 - 4 * abs(u - 0.5);
    f_inst = f_IF_Hz + (sweep_bw_Hz / 2) * tri;
    dt = [0, diff(t)];
    phase = initial_phase_rad + 2*pi*cumsum(f_inst .* dt);
    y = exp(1j * phase);
end

function y = GNSSLLM_pulsedChirpWaveform(t, pulse_centers_s, pulse_width_s, sweep_bw_Hz, upchirp_true, f_IF_Hz)
    y = zeros(size(t));
    k = sweep_bw_Hz / pulse_width_s;
    if upchirp_true
        f0 = f_IF_Hz - sweep_bw_Hz / 2;
        direction = 1;
    else
        f0 = f_IF_Hz + sweep_bw_Hz / 2;
        direction = -1;
    end

    for ii = 1:numel(pulse_centers_s)
        tau = t - pulse_centers_s(ii);
        idx = abs(tau) <= pulse_width_s / 2;
        local_t = tau(idx) + pulse_width_s / 2;
        gate = 0.5 - 0.5 * cos(2*pi*local_t / pulse_width_s);
        phase = 2*pi * (f0 * local_t + 0.5 * direction * k * local_t.^2);
        y(idx) = y(idx) + gate .* exp(1j * phase);
    end
end


function summary = GNSSLLM_channelSummary(Channel, ParamChannel)
    summary = struct();
    if isfield(Channel, 'L_pathsG2A'), summary.L_pathsG2A = Channel.L_pathsG2A; end
    if isfield(Channel, 'DelG2A'), summary.DelG2A = Channel.DelG2A; end
    if isfield(Channel, 'Av_powers_dBA2G'), summary.Av_powers_dBA2G = Channel.Av_powers_dBA2G; end
    if isfield(ParamChannel, 'Max_Doppler_G2A'), summary.Max_Doppler_G2A = ParamChannel.Max_Doppler_G2A; end
    summary.note = 'Large channel coefficient arrays are not written to JSON metadata; raw IQ already contains their effect.';
end
function label = GNSSLLM_decodeJammerParams(jam_type, jam_param, jsr_dB, fs, total_samples)
    label = struct();
    label.interference_present = jam_type ~= 1;
    label.jsr_dB = jsr_dB;
    
    % Calculate duration in ms for bounding boxes
    dur_ms = (total_samples / fs) * 1e3; 
    
    switch jam_type
        case 1
            label.type = 'No intentional jammer is present; the spectrogram contains only GNSS spread-spectrum background and receiver noise.';
            label.jsr_dB = NaN;
            label.num_components = 0;
            label.bounding_boxes = {};
        case 2
            label.type = 'Single-tone AM/CW jammer.';
            f0s_MHz = jam_param{1} / 1e6;
            boxes = cell(1, numel(f0s_MHz));
            for i = 1:numel(f0s_MHz)
                boxes{i} = GNSSLLM_physicsToBox(f0s_MHz(i), 0, 0, dur_ms, fs, dur_ms);
            end
            label.num_components = 1;
            label.bounding_boxes = boxes;
        case 3
            BW_MHz = jam_param{1} / 1e6;
            f0_MHz = jam_param{5} / 1e6;
            label.type = 'Single periodic chirp jammer.';
            label.sweep_bandwidth_MHz = BW_MHz;
            label.sweep_period_us = jam_param{2} * 1e6;
            label.component_direction = GNSSLLM_chirpDirection(jam_param{3});
            label.num_components = 1;
            label.bounding_boxes = {GNSSLLM_physicsToBox(f0_MHz, BW_MHz, 0, dur_ms, fs, dur_ms)};
        case 4
            label.type = 'Frequency-hopping tone jammer.';

            % jam_param{1}: candidate hopping frequencies, Hz
            % jam_param{2}: amplitudes, linear scale
            % jam_param{3}: dwell time, seconds
            % jam_param{4}: hopping sequence, indices into jam_param{1}
            % jam_param{5}: initial phase, rad
            % jam_param{6}: optional IF / Doppler reference, Hz

            hop_freqs_MHz = GNSSLLM_toRow(jam_param{1}) / 1e6;
            hop_amplitudes = GNSSLLM_toRow(jam_param{2});
            dwell_s = jam_param{3};
            hop_seq = GNSSLLM_toRow(jam_param{4});

            f_IF_MHz = 0;
            if numel(jam_param) >= 6 && ~isempty(jam_param{6}) && all(~isnan(jam_param{6}))
                f_IF_MHz = jam_param{6} / 1e6;
                if numel(f_IF_MHz) > 1
                    f_IF_MHz = f_IF_MHz(1);
                end
            end

            % 实际显示在 STFT 里的频率偏移
            observed_hop_freqs_MHz = hop_freqs_MHz + f_IF_MHz;

            label.num_hop_frequencies = numel(hop_freqs_MHz);
            label.num_components = 1;
            label.hop_frequencies_MHz = observed_hop_freqs_MHz;
            label.relative_hop_frequencies_MHz = hop_freqs_MHz;
            label.hop_amplitudes_linear = hop_amplitudes;
            label.dwell_time_us = dwell_s * 1e6;
            label.hop_sequence = hop_seq;
            label.initial_phase_rad = jam_param{5};

            % 根据 dwell time 生成每个跳频片段的 bounding box
            dwell_samples = max(1, round(dwell_s * fs));
            n_slots = ceil(total_samples / dwell_samples);
            label.num_hop_segments = n_slots;

            hop_seq_full = repmat(hop_seq, 1, ceil(n_slots / numel(hop_seq)));
            hop_seq_full = hop_seq_full(1:n_slots);
            hop_seq_full = max(1, min(numel(observed_hop_freqs_MHz), hop_seq_full));

            boxes = cell(1, n_slots);
            trajectory_MHz = zeros(1, n_slots);

            for i = 1:n_slots
                sample_start = (i - 1) * dwell_samples;
                sample_end = min(i * dwell_samples, total_samples);

                t0_ms = sample_start / fs * 1e3;
                t1_ms = sample_end / fs * 1e3;

                freq_idx = hop_seq_full(i);
                fc_MHz = observed_hop_freqs_MHz(freq_idx);
                trajectory_MHz(i) = fc_MHz;

                % BW = 0 表示单音跳频；
                % 你的 GNSSLLM_physicsToBox() 会自动给单音一个最小宽度
                boxes{i} = GNSSLLM_physicsToBox(fc_MHz, 0, t0_ms, t1_ms, fs, dur_ms);
            end

            label.frequency_trajectory_MHz = trajectory_MHz;
            label.hop_segment_bounding_boxes = boxes;
            f_min_MHz = min(observed_hop_freqs_MHz);
            f_max_MHz = max(observed_hop_freqs_MHz);
            label.bounding_boxes = {GNSSLLM_physicsToBox( ...
                (f_min_MHz+f_max_MHz)/2, f_max_MHz-f_min_MHz, 0, dur_ms, fs, dur_ms)};
        case 5
            label.type = 'Single-tone FM jammer.';
            f0s_MHz = jam_param{1} / 1e6;
            boxes = cell(1, numel(f0s_MHz));
            for i = 1:numel(f0s_MHz)
                boxes{i} = GNSSLLM_physicsToBox(f0s_MHz(i), 0, 0, dur_ms, fs, dur_ms);
            end
            label.bounding_boxes = boxes;
        case 6
            BW_MHz = jam_param{1} / 1e6;
            f0s_MHz = GNSSLLM_toRow(jam_param{5}) / 1e6;
            label.type = 'Dual-chirp jammer with one up-swept and one down-swept component.';
            
            num_comps = max(numel(BW_MHz), numel(f0s_MHz));
            boxes = cell(1, num_comps);
            for i = 1:num_comps
                f0 = f0s_MHz(min(i, end));
                bw = BW_MHz(min(i, end));
                boxes{i} = GNSSLLM_physicsToBox(f0, bw, 0, dur_ms, fs, dur_ms);
            end
            label.num_components = 2;
            label.component_directions = {'up', 'down'};
            label.sweep_periods_us = GNSSLLM_toRow(jam_param{2}) * 1e6;
            label.bounding_boxes = boxes;
        case 7
            BW_MHz = jam_param{1} / 1e6;
            f0_MHz = jam_param{5} / 1e6;
            label.type = 'Generic multi-chirp jammer.';
            
            % 修复点：动态适应标量或向量
            num_comps = max(numel(BW_MHz), numel(f0_MHz));
            boxes = cell(1, num_comps);
            for i = 1:num_comps
                f0 = f0_MHz(min(i, end));
                bw = BW_MHz(min(i, end));
                boxes{i} = GNSSLLM_physicsToBox(f0, bw, 0, dur_ms, fs, dur_ms);
            end
            label.bounding_boxes = boxes;
            label.num_components = num_comps;
            label.component_directions = cell(1, num_comps);
            for i = 1:num_comps
                label.component_directions{i} = GNSSLLM_chirpDirection(jam_param{3}(i));
            end
            label.sweep_periods_us = GNSSLLM_toRow(jam_param{2}) * 1e6;
        case 8
            BW_MHz = jam_param{1} / 1e6;
            f0_MHz = jam_param{5} / 1e6;
            label.type = 'Borio-style fixed single chirp jammer.';
            label.bounding_boxes = {GNSSLLM_physicsToBox(f0_MHz, BW_MHz, 0, dur_ms, fs, dur_ms)};
        case 9
            pulse_width_us = jam_param{1} * 1e6;
            pair_spacing_us = jam_param{2} * 1e6;
            first_pulse_times_us = GNSSLLM_toRow(jam_param{3}) * 1e6;
            f0_MHz = jam_param{4} / 1e6;
            pulse_times_us = sort([first_pulse_times_us, first_pulse_times_us + pair_spacing_us]);
            BW_MHz = 0.882 / jam_param{1} / 1e6;
            label.type = 'DME-like pulse-pair jammer.';
            label.pulse_width_us = pulse_width_us;
            label.pulse_pair_spacing_us = pair_spacing_us;
            label.num_pulse_pairs = numel(first_pulse_times_us);
            label.num_pulses = numel(pulse_times_us);
            label.pulse_times_us = pulse_times_us;
            label.if_offset_MHz = f0_MHz;
            label.effective_bandwidth_MHz = BW_MHz;
            label.num_components = 1;
            label.event_bounding_boxes = GNSSLLM_eventBoxes( ...
                pulse_times_us, max(pulse_width_us, 2.5), f0_MHz, BW_MHz, dur_ms, fs);
            label.bounding_boxes = {GNSSLLM_physicsToBox(f0_MHz, BW_MHz, 0, dur_ms, fs, dur_ms)};
        case 10
            label.type = 'Narrowband noise jammer.';
            BW_MHz = jam_param{1} / 1e6;
            label.bandwidth_MHz = BW_MHz;
            label.num_components = 1;
            label.bounding_boxes = {GNSSLLM_physicsToBox(0, BW_MHz, 0, dur_ms, fs, dur_ms)};
        case 11
            label.type = 'Multi-tone AM/CW jammer.';
            f0s_MHz = jam_param{1} / 1e6;
            boxes = cell(1, numel(f0s_MHz));
            for i = 1:numel(f0s_MHz)
                boxes{i} = GNSSLLM_physicsToBox(f0s_MHz(i), 0, 0, dur_ms, fs, dur_ms);
            end
            label.num_components = numel(f0s_MHz);
            label.bounding_boxes = boxes;
        case 12
            label.type = 'Multi-tone FM jammer.';
            f0s_MHz = jam_param{1} / 1e6;
            boxes = cell(1, numel(f0s_MHz));
            for i = 1:numel(f0s_MHz)
                boxes{i} = GNSSLLM_physicsToBox(f0s_MHz(i), 0, 0, dur_ms, fs, dur_ms);
            end
            label.bounding_boxes = boxes;
        case 13
            pulse_width_us = jam_param{1} * 1e6;
            pulse_pattern = jam_param{2};
            pri_s = jam_param{3};
            start_delay_s = jam_param{4};
            num_pulses = jam_param{5};
            pulse_times_us = GNSSLLM_toRow(jam_param{6}) * 1e6;
            f0_MHz = jam_param{7} / 1e6;
            BW_MHz = jam_param{8} / 1e6;
            label.type = 'Pulse-train jammer.';
            label.pulse_width_us = pulse_width_us;
            label.if_offset_MHz = f0_MHz;
            label.effective_bandwidth_MHz = BW_MHz;
            label.pulse_pattern = pulse_pattern;
            label.num_components = 1;
            label.num_pulses = numel(pulse_times_us);
            label.pulse_times_us = pulse_times_us;
            if strcmp(pulse_pattern, 'periodic')
                label.pulse_repetition_interval_us = pri_s * 1e6;
                label.start_delay_us = start_delay_s * 1e6;
            else
                label.requested_num_pulses = num_pulses;
            end
            label.event_bounding_boxes = GNSSLLM_eventBoxes( ...
                pulse_times_us, max(pulse_width_us, 2.5), f0_MHz, BW_MHz, dur_ms, fs);
            label.bounding_boxes = {GNSSLLM_physicsToBox(f0_MHz, BW_MHz, 0, dur_ms, fs, dur_ms)};
        case 14
            BW_MHz = jam_param{1} / 1e6;
            sweep_period_us = jam_param{2} * 1e6;
            f0_MHz = jam_param{3} / 1e6;
            initial_phase_rad = jam_param{4};
            label.type = 'Triangular chirp jammer.';
            label.sweep_bandwidth_MHz = BW_MHz;
            label.sweep_period_us = sweep_period_us;
            label.if_offset_MHz = f0_MHz;
            label.initial_phase_rad = initial_phase_rad;
            label.frequency_trajectory = 'periodic triangular up-and-down sweep';
            label.num_components = 1;
            label.bounding_boxes = {GNSSLLM_physicsToBox(f0_MHz, BW_MHz, 0, dur_ms, fs, dur_ms)};
        case 15
            BW_MHz = jam_param{1} / 1e6;
            pulse_width_us = jam_param{2} * 1e6;
            pri_us = jam_param{3} * 1e6;
            direction = GNSSLLM_chirpDirection(jam_param{4});
            f0_MHz = jam_param{5} / 1e6;
            start_delay_us = jam_param{6} * 1e6;
            pulse_times_us = GNSSLLM_toRow(jam_param{7}) * 1e6;
            label.type = 'Pulsed chirp jammer.';
            label.sweep_bandwidth_MHz = BW_MHz;
            label.pulse_width_us = pulse_width_us;
            label.pulse_repetition_interval_us = pri_us;
            label.component_direction = direction;
            label.if_offset_MHz = f0_MHz;
            label.start_delay_us = start_delay_us;
            label.pulse_pattern = 'periodic pulsed LFM chirp';
            label.num_components = 1;
            label.num_pulses = numel(pulse_times_us);
            label.pulse_times_us = pulse_times_us;
            label.event_bounding_boxes = GNSSLLM_eventBoxes( ...
                pulse_times_us, pulse_width_us, f0_MHz, BW_MHz, dur_ms, fs);
            label.bounding_boxes = {GNSSLLM_physicsToBox(f0_MHz, BW_MHz, 0, dur_ms, fs, dur_ms)};
        otherwise
            label.type = 'Unknown jammer type code.';
            label.bounding_boxes = {};
    end
    
    label = GNSSLLM_roundNumericFields(label, 2);
end

function [jammer_iq, label, shift_meta] = GNSSLLM_shiftJammerToFrequencyRegion(jammer_iq, label, target_request, fs_Hz)
    [current_x, half_width_px] = GNSSLLM_labelFrequencyBoxStats(label);
    if isnumeric(target_request)
        target_x = target_request;
        edge_guard_px = 10;
        target_x = min(max(target_x, half_width_px + edge_guard_px), ...
            1000 - half_width_px - edge_guard_px);
        target_region = GNSSLLM_frequencyPixelRegion(target_x);
    else
        target_region = target_request;
        target_x = GNSSLLM_sampleTargetFrequencyPixel(target_region, half_width_px);
    end
    
    dx = target_x - current_x;
    f_shift_Hz = dx / 1000 * fs_Hz;
    t = (0:numel(jammer_iq)-1).' / fs_Hz;
    jammer_iq = jammer_iq(:) .* exp(1j * 2*pi*f_shift_Hz*t);
    
    label = GNSSLLM_shiftLabelFrequency(label, f_shift_Hz, fs_Hz);
    label.target_frequency_region = target_region;
    label.frequency_region = target_region;
    label.target_frequency_center_px = target_x;
    label.frequency_center_MHz = GNSSLLM_frequencyPixelToMHz(current_x + dx, fs_Hz);
    label.if_offset_MHz = label.frequency_center_MHz;
    label.applied_frequency_shift_MHz = f_shift_Hz / 1e6;
    label = GNSSLLM_roundNumericFields(label, 2);
    
    shift_meta = struct('applied_frequency_shift_Hz', f_shift_Hz, ...
        'target_frequency_region', target_region, ...
        'frequency_region', target_region, ...
        'target_frequency_center_px', target_x);
end

function [center_x, half_width_px] = GNSSLLM_labelFrequencyBoxStats(label)
    center_x = 500;
    half_width_px = 0;
    if ~isfield(label, 'bounding_boxes') || isempty(label.bounding_boxes)
        return;
    end
    
    boxes = label.bounding_boxes;
    min_edge = inf;
    max_edge = -inf;
    for ii = 1:numel(boxes)
        if iscell(boxes)
            b = boxes{ii};
        else
            b = boxes(ii, :);
        end
        if isempty(b) || numel(b) < 4
            continue;
        end
        min_edge = min(min_edge, min(b(2), b(4)));
        max_edge = max(max_edge, max(b(2), b(4)));
    end
    
    if isfinite(min_edge) && isfinite(max_edge)
        center_x = (min_edge + max_edge) / 2;
        half_width_px = (max_edge - min_edge) / 2;
    end
end

function target_x = GNSSLLM_sampleTargetFrequencyPixel(target_region, half_width_px)
    switch target_region
        case 'lower'
            target_range = [200, 420];
        case 'center'
            target_range = [475, 525];
        case 'upper'
            target_range = [580, 800];
        otherwise
            error('Unknown target frequency region: %s', target_region);
    end
    
    edge_guard_px = 10;
    feasible_min = half_width_px + edge_guard_px;
    feasible_max = 1000 - half_width_px - edge_guard_px;
    lo = max(target_range(1), feasible_min);
    hi = min(target_range(2), feasible_max);
    
    if lo <= hi
        target_x = lo + rand() * (hi - lo);
    else
        target_x = min(max(mean(target_range), feasible_min), feasible_max);
    end
end

function label = GNSSLLM_shiftLabelFrequency(label, f_shift_Hz, fs_Hz)
    dx = round(f_shift_Hz / fs_Hz * 1000);
    box_fields = {'bounding_boxes', 'event_bounding_boxes', 'hop_segment_bounding_boxes'};
    for jj = 1:numel(box_fields)
        field_name = box_fields{jj};
        if isfield(label, field_name) && ~isempty(label.(field_name))
            for ii = 1:numel(label.(field_name))
                b = label.(field_name){ii};
                b(2) = max(0, min(1000, b(2) + dx));
                b(4) = max(0, min(1000, b(4) + dx));
                label.(field_name){ii} = b;
            end
        end
    end
    
    shift_MHz = f_shift_Hz / 1e6;
    freq_fields = {'hop_frequencies_MHz', ...
        'frequency_trajectory_MHz', 'if_offset_MHz', 'if_offsets_MHz'};
    for ii = 1:numel(freq_fields)
        fname = freq_fields{ii};
        if isfield(label, fname) && isnumeric(label.(fname))
            label.(fname) = label.(fname) + shift_MHz;
        end
    end
end

function f_MHz = GNSSLLM_frequencyPixelToMHz(x, fs_Hz)
    f_MHz = (x / 1000 - 0.5) * fs_Hz / 1e6;
end

function obj = GNSSLLM_roundNumericFields(obj, ndigits)
    if isstruct(obj)
        for ii = 1:numel(obj)
            names = fieldnames(obj(ii));
            for jj = 1:numel(names)
                fname = names{jj};
                obj(ii).(fname) = GNSSLLM_roundNumericFields(obj(ii).(fname), ndigits);
            end
        end

    elseif iscell(obj)
        for ii = 1:numel(obj)
            obj{ii} = GNSSLLM_roundNumericFields(obj{ii}, ndigits);
        end

    elseif isnumeric(obj)
        scale = 10^ndigits;
        obj = round(obj * scale) / scale;

    else
        % char, string, logical, etc. remain unchanged
    end
end

function label = GNSSLLM_addReceiverReferencedFrequencies(label, receiver) %#ok<INUSD>
    label.frequency_reference = 'baseband offsets relative to receiver center_frequency_MHz in the input context';
end

function direction = GNSSLLM_chirpDirection(upchirp_true)
    if upchirp_true == 1
        direction = 'up';
    else
        direction = 'down';
    end
end

function name = GNSSLLM_jammerTypeName(code)
    switch code
        case 1,  name = 'no_jammer';
        case 2,  name = 'single_tone_AM_CW';
        case 3,  name = 'single_chirp_random_BW';
        case 4,  name = 'frequency_hopper';
        case 5,  name = 'single_tone_FM';
        case 6,  name = 'dual_chirp';
        case 7,  name = 'generic_multichirp';
        case 8,  name = 'borio_single_chirp';
        case 9,  name = 'DME_like_pulse_pair';
        case 10, name = 'narrowband_noise';
        case 11, name = 'multi_tone_AM_CW';
        case 12, name = 'multi_tone_FM';
        case 13, name = 'pulse_train_jammer';
        case 14, name = 'triangular_chirp';
        case 15, name = 'pulsed_chirp';
        otherwise, name = sprintf('unknown_%d', code);
    end
end

function GNSSLLM_saveManifest(manifest, cfg)
    manifest_path = fullfile(cfg.output_root, 'manifest.mat');
    % Resolve stored paths from the directory containing the manifest.
    cfg.output_root = '.';
    save(manifest_path, 'manifest', 'cfg', '-v7.3');
end

function files = GNSSLLM_saveOutputs(rx_iq, gnss_iq, jammer_iq, scenario, cfg)
    % Keep portable paths in JSONL and MAT metadata. Resolve them only for file I/O.
    raw_path = '';
    if cfg.save_raw_mat
        raw_path = ['raw/' scenario.sample_id '.mat'];
    end
    stft_path = '';

    if cfg.generate_author_stft_bmp
        stft_path = ['views/stft_author_bmp/' scenario.sample_id '.bmp'];
        GNSSLLM_saveAuthorStyleSTFT(rx_iq, scenario.sample_rate_Hz, ...
            fullfile(cfg.output_root, stft_path), cfg);
    end

    files = struct('raw_mat', raw_path, ...
        'stft_author_bmp', stft_path);
end

function GNSSLLM_saveAuthorStyleSTFT(x, fs, outPath, cfg)
    try
        x = reshape(x, 1, []);
        method = cfg.image_method;

        fig = figure('Visible', 'off');
        [SY, FY, TY] = Fct_generateImage(x, fs, method);
        P = real(SY .* conj(SY));
        %P = 10 * log10(real(SY .* conj(SY)) + eps);
        %P = max(P, max(P(:)) - 40);
        imagesc(TY * 1e6, FY / 1e6, P);
        set(gca, 'YDir', 'Normal');
        set(gca, 'Visible', 'off');
        set(gca, 'Position', [0 0 1 1]);

        output_size = cfg.image_size_px;
        resolution = cfg.image_resolution_dpi;
        set(gcf, 'PaperUnits', 'inches', 'PaperPosition', [0 0 output_size / resolution]);
        print(outPath, '-dbmp', ['-r' num2str(resolution)]);
        close(fig);
    catch ME
        warning('Failed to save author-style STFT image: %s', ME.message);
        if exist('fig', 'var') && ishghandle(fig)
            close(fig);
        end
    end
end

function input_context = GNSSLLM_makeInputContext(scenario)
    r = scenario.receiver;
    ref = scenario.gnss(1);
    input_context = struct();
    input_context.image = scenario.files.stft_author_bmp;
    input_context.modality = 'STFT_spectrogram_image';
    input_context.receiver = struct( ...
        'frequency_label', ref.frequency_label, ...
        'chiprate_Mcps', ref.chiprate_Hz/1e6, ...
        'center_frequency_MHz', r.center_frequency_Hz/1e6, ...
        'sample_rate_Msps', r.sample_rate_Hz/1e6, ...
        'observation_duration_ms', r.duration_s*1e3, ...
        'baseband_offset_span_MHz', r.baseband_frequency_span_Hz/1e6, ...
        'cn0_dBHz', round(scenario.estimated_scene_cn0_dBHz, 1));
end

function caption = GNSSLLM_denseCaption(scenario, input_context)
    sigParts = {};
    for ii = 1:numel(scenario.gnss)
        prns = [];
        for jj = 1:numel(scenario.gnss(ii).satellites)
            prns(end+1) = scenario.gnss(ii).satellites(jj).prn; 
        end
        sigParts{end+1} = sprintf('%s %s background using %s spreading/modulation, PRNs %s', ...
            scenario.gnss(ii).constellation, scenario.gnss(ii).frequency_label, ...
            scenario.gnss(ii).modulation, mat2str(prns)); 
    end

    if ~scenario.interference_present
        jamText = 'No intentional interference is labeled; the scene is dominated by spread-spectrum GNSS background and receiver noise.';
    else
        jamParts = cell(1, scenario.num_interferences);
        for ii = 1:scenario.num_interferences
            jamParts{ii} = sprintf('%s at %.1f dB JSR', ...
                scenario.interferences(ii).type_name, scenario.interferences(ii).jsr_dB);
        end
        jamText = sprintf('%d intentional interference sources are present: %s. The nominal aggregate JSR is %.1f dB.', ...
            scenario.num_interferences, GNSSLLM_join(jamParts, '; '), scenario.aggregate_jsr_dB);
    end

r = input_context.receiver;
    % 加入场景基准 C/N0 描述，并修正 observation duration 的单位为 ms
    caption = sprintf(['The input consists of a complex-baseband STFT spectrogram and calibrated receiver context. ', ...
        'The RF group is %s, center frequency %.3f MHz, sample rate %.2f Msps, observation duration %.3f ms, ', ...
        'and the frequency axis is referenced to baseband offset from the receiver center. ', ...
        'The baseline scene carrier-to-noise ratio is approximately %.1f dB-Hz. ', ...
        'The GNSS background contains %s. %s'], ...
        scenario.rf_group, r.center_frequency_MHz, r.sample_rate_Msps, r.observation_duration_ms, ...
        r.cn0_dBHz, ...
        GNSSLLM_join(sigParts, '; '), jamText);
end

function target = GNSSLLM_makeTargetLabel(scenario)
    target = struct();
    target.interference_present = scenario.interference_present;
    target.num_interferences = scenario.num_interferences;
    target.num_interference_sources = scenario.num_interferences;
    target.aggregate_jsr_dB = scenario.aggregate_jsr_dB;
    target.test_jsr_group_dB = scenario.test_jsr_group_dB;
    target.aggregate_jsr_definition = '10*log10(sum(10.^(component_jsr_dB/10))) using nominal source JSR values';
    target.interference_type_codes = [scenario.interferences.type_code];
    target.interference_types = {scenario.interferences.type_name};
    target.target_frequency_center_px = [scenario.interferences.target_frequency_center_px];
    target.interferences = cell(1, scenario.num_interferences);
    target.bounding_boxes = {};

    for ii = 1:scenario.num_interferences
        component = scenario.interferences(ii).label_parameters;
        component.source_index = ii;
        component.type_code = scenario.interferences(ii).type_code;
        component.type_name = scenario.interferences(ii).type_name;
        component.jsr_dB = scenario.interferences(ii).jsr_dB;
        target.interferences{ii} = component;

        if isfield(component, 'bounding_boxes') && ~isempty(component.bounding_boxes)
            target.bounding_boxes = [target.bounding_boxes, component.bounding_boxes]; %#ok<AGROW>
        end
    end

    target.task = 'multi-interference classification, parameter extraction, source counting, and visual grounding from an STFT spectrogram';
    target = GNSSLLM_roundNumericFields(target, 2);
end

function txt = GNSSLLM_sceneJammerTypeSummary(scenario)
    if ~scenario.interference_present
        txt = 'no_jammer';
        return;
    end
    txt = GNSSLLM_join({scenario.interferences.type_name}, ' + ');
end

function y = GNSSLLM_toRow(x)
    y = reshape(x, 1, []);
end

function sig = GNSSLLM_getSignalInfo(catalog, repo_signal)
    idx = find(strcmp({catalog.repo_signal}, repo_signal), 1, 'first');
    if isempty(idx)
        error('Unknown repo signal: %s', repo_signal);
    end
    sig = catalog(idx);
end

function y = GNSSLLM_matchLength(x, N)
    x = x(:);
    if length(x) == N
        y = x;
    elseif length(x) > N
        y = x(1:N);
    else
        y = [x; complex(zeros(N-length(x), 1))];
    end
end

function out = GNSSLLM_cellToJsonable(c)
    out = cell(size(c));
    for ii = 1:numel(c)
        out{ii} = c{ii};
    end
end

function s = GNSSLLM_mergeStructs(a, b)
    s = a;
    names = fieldnames(b);
    for ii = 1:numel(names)
        s.(names{ii}) = b.(names{ii});
    end
end

function GNSSLLM_writeJson(pathName, obj)
    fid = fopen(pathName, 'w');
    if fid < 0
        error('Cannot write JSON file: %s', pathName);
    end
    cleaner = onCleanup(@() fclose(fid)); 
    fprintf(fid, '%s', jsonencode(obj));
end

function GNSSLLM_makeDirs(cfg)
    dirs = {cfg.output_root, ...
        fullfile(cfg.output_root, 'labels'), ...
        fullfile(cfg.output_root, 'views'), ...
        fullfile(cfg.output_root, 'views', 'stft_author_bmp')};
    if cfg.save_raw_mat
        dirs{end+1} = fullfile(cfg.output_root, 'raw');
    end
    for ii = 1:numel(dirs)
        if ~exist(dirs{ii}, 'dir')
            mkdir(dirs{ii});
        end
    end
end

function GNSSLLM_maybeAddPath(pathName)
    if exist(pathName, 'dir')
        addpath(genpath(pathName));
    end
end

function GNSSLLM_closeFiles(varargin)
    for ii = 1:nargin
        if varargin{ii} > 0
            fclose(varargin{ii});
        end
    end
end

function txt = GNSSLLM_join(parts, sep)
    if isempty(parts)
        txt = '';
        return;
    end
    txt = parts{1};
    for ii = 2:numel(parts)
        txt = [txt sep parts{ii}]; 
    end
end

function y = GNSSLLM_forceJsonArray(x)
    if isempty(x)
        y = {};
    else
        y = num2cell(reshape(x, 1, []));
    end
end

function boxes = GNSSLLM_eventBoxes(event_times_us, visible_width_us, f0_MHz, bw_MHz, dur_ms, fs_Hz)
    event_times_us = GNSSLLM_toRow(event_times_us);
    boxes = cell(1, numel(event_times_us));
    half_width_us = visible_width_us / 2;
    for ii = 1:numel(event_times_us)
        t0_ms = max(0, event_times_us(ii) - half_width_us) / 1e3;
        t1_ms = min(dur_ms * 1e3, event_times_us(ii) + half_width_us) / 1e3;
        boxes{ii} = GNSSLLM_physicsToBox(f0_MHz, bw_MHz, t0_ms, t1_ms, fs_Hz, dur_ms);
    end
end

function box = GNSSLLM_physicsToBox(f_center_MHz, bw_MHz, t_start_ms, t_end_ms, fs_Hz, duration_ms)
    % 转换物理频段和时间段为 Qwen-VL 标准的 [0, 1000] 归一化坐标系
    % 格式: [ymin, xmin, ymax, xmax]
    fs_MHz = fs_Hz / 1e6;

    % X轴：频率从 [-fs_MHz/2, fs_MHz/2] 映射到 [0, 1000]
    f_min = f_center_MHz - bw_MHz/2;
    f_max = f_center_MHz + bw_MHz/2;
    xmin = round((f_min - (-fs_MHz/2)) / fs_MHz * 1000);
    xmax = round((f_max - (-fs_MHz/2)) / fs_MHz * 1000);

    % Y轴：时间从 [0, duration_ms] 映射到 [0, 1000]
    ymin = round((t_start_ms / duration_ms) * 1000);
    ymax = round((t_end_ms / duration_ms) * 1000);

    % 边界裁切，防止超出 [0, 1000] 的范围
    xmin = max(0, min(1000, xmin));
    xmax = max(0, min(1000, xmax));
    ymin = max(0, min(1000, ymin));
    ymax = max(0, min(1000, ymax));
    
    % 对于单音干扰(线宽理论为0)，强制给一个 10 的归一化像素宽度防止大模型无法识别
    if xmax - xmin < 10
        center_x = (xmin + xmax) / 2;
        xmin = max(0, round(center_x - 5));
        xmax = min(1000, round(center_x + 5));
    end

    box = [ymin, xmin, ymax, xmax];
end
