function [Interf_sign_withch, jam_info] = Fct_jammer_withchgpt( ...
    ParamJam, ParamSim, ParamChannel, Channel, jam_param, jJSR, jam_type, gnssband)

%% Variables allocation
TotalSamples       = ParamSim.TotalSamples(gnssband);
JSR_dB             = ParamJam.JSR_dB_Vec(jJSR);
fs                 = ParamSim.Fs;
alpha_chG2A        = Channel.Alpha_chG2A;
delG2A             = Channel.DelG2A;

%% ===== Initialize jammer information struct =====
jam_info = struct();

jam_info.jam_type             = jam_type;
jam_info.jam_type_name        = getJammerTypeName(jam_type);
jam_info.gnssband             = gnssband;
jam_info.total_samples        = TotalSamples;
jam_info.fs_Hz                = fs;
jam_info.jsr_index            = jJSR;
jam_info.JSR_dB               = JSR_dB;
jam_info.JSR_linear           = 10.^(JSR_dB/10);
jam_info.jam_ampl_after_JSR   = sqrt(10.^(JSR_dB/10));

% 保存原始jam_param，便于追溯
jam_info.raw_jam_param        = jam_param;

% 信道参数。alpha可能是复数，所以拆成real/imag/abs/angle，方便jsonencode和后续训练。
% jam_info.channel = struct();
% jam_info.channel.delG2A_samples          = delG2A;
% jam_info.channel.alpha_chG2A_real        = real(alpha_chG2A);
% jam_info.channel.alpha_chG2A_imag        = imag(alpha_chG2A);
% jam_info.channel.alpha_chG2A_abs         = abs(alpha_chG2A);
% jam_info.channel.alpha_chG2A_angle_rad   = angle(alpha_chG2A);
% jam_info.channel.doppler_G2A_Hz          = ParamChannel.Max_Doppler_G2A(gnssband);

jam_info.params = struct();

%% Generate different types of jammers
switch jam_type

    case 1 % no jamming
        Interf_sign = zeros(1, TotalSamples);

        jam_info.params.description = 'no_jamming';
        jam_info.params.enabled = false;

    case 2 % single-tone AM
        cwi_freq_raw = jam_param{1};
        cwi_ampl_raw = jam_param{2};

        cwi_ampl = cwi_ampl_raw ./ cwi_ampl_raw(1);
        cwi_freq = cwi_freq_raw;

        tax1 = (0 : TotalSamples-1) / fs;
        Interf_sign = zeros(1, TotalSamples);

        for i = 1:length(cwi_ampl)
            Interf_sign = Interf_sign + ...
                cwi_ampl(i) .* exp(1j * 2*pi*cwi_freq(i)*tax1);
        end

        jam_info.params.description       = 'single-tone AM continuous wave interference';
        jam_info.params.num_tones         = length(cwi_freq);
        jam_info.params.cwi_freq_Hz       = cwi_freq;
        jam_info.params.cwi_ampl_raw      = cwi_ampl_raw;
        jam_info.params.cwi_ampl_norm     = cwi_ampl;

    case 11 % multiple-tone AM
        cwi_freq_raw = jam_param{1};
        cwi_ampl_raw = jam_param{2};

        cwi_ampl = cwi_ampl_raw ./ cwi_ampl_raw(1);
        cwi_freq = cwi_freq_raw;

        tax1 = (0 : TotalSamples-1) / fs;
        Interf_sign = zeros(1, TotalSamples);

        for i = 1:length(cwi_ampl)
            Interf_sign = Interf_sign + ...
                cwi_ampl(i) .* exp(1j * (2*pi*cwi_freq(i)*tax1 + rand()*2*pi));
        end

        jam_info.params.description       = 'multiple-tone AM continuous wave interference';
        jam_info.params.num_tones         = length(cwi_freq);
        jam_info.params.cwi_freq_Hz       = cwi_freq;
        jam_info.params.cwi_ampl_raw      = cwi_ampl_raw;
        jam_info.params.cwi_ampl_norm     = cwi_ampl;
    case 3 % single chirp jammer
        cwi_ampl      = 1;
        SweepRange_Hz = jam_param{1};
        SweepPeriod_s = jam_param{2};
        upchirp_true  = jam_param{3};
        phi0          = jam_param{4};
        f_IF_Hz       = jam_param{5};
        Time_window_s = TotalSamples / fs;

        chirp_wave = Fct_generatechirp_jammer( ...
            fs, SweepRange_Hz, SweepPeriod_s, upchirp_true, ...
            Time_window_s, phi0, f_IF_Hz);

        Interf_sign = cwi_ampl * chirp_wave(1:TotalSamples);

        jam_info.params.description       = 'single chirp jammer';
        jam_info.params.cwi_ampl          = cwi_ampl;
        jam_info.params.SweepRange_Hz     = SweepRange_Hz;
        jam_info.params.SweepPeriod_s     = SweepPeriod_s;
        jam_info.params.upchirp_true      = upchirp_true;
        jam_info.params.phi0_rad          = phi0;
        jam_info.params.f_IF_Hz           = f_IF_Hz;
        jam_info.params.Time_window_s     = Time_window_s;
        jam_info.params.chirp_slope_Hz_s  = SweepRange_Hz / SweepPeriod_s;

    case 4 % frequency-hopping tone jammer
        hop_freqs_Hz = reshape(jam_param{1}, 1, []);
        hop_ampl_raw = reshape(jam_param{2}, 1, []);
        dwell_s      = jam_param{3};
        hop_seq      = reshape(jam_param{4}, 1, []);
        phi0         = jam_param{5};

        hop_ampl = hop_ampl_raw ./ hop_ampl_raw(1);
        f_IF_Hz = 0;
        if numel(jam_param) >= 6 && ~isempty(jam_param{6}) && all(~isnan(jam_param{6}))
            f_IF_Hz = jam_param{6};
            if numel(f_IF_Hz) > 1
                f_IF_Hz = f_IF_Hz(gnssband);
            end
        end

        if numel(hop_freqs_Hz) ~= numel(hop_ampl)
            error('For frequency-hopping jammer, jam_param{1} and jam_param{2} should have equal length.');
        end
        if isempty(hop_seq)
            error('For frequency-hopping jammer, jam_param{4} hopping sequence cannot be empty.');
        end

        dwell_samples = max(1, round(dwell_s * fs));
        n_slots = ceil(TotalSamples / dwell_samples);
        hop_seq_full = repmat(hop_seq, 1, ceil(n_slots / numel(hop_seq)));
        hop_seq_full = hop_seq_full(1:n_slots);
        hop_seq_full = max(1, min(numel(hop_freqs_Hz), hop_seq_full));

        f_inst = zeros(1, TotalSamples);
        a_inst = zeros(1, TotalSamples);
        for slot = 1:n_slots
            sample_start = (slot - 1) * dwell_samples + 1;
            sample_end = min(slot * dwell_samples, TotalSamples);

            freq_idx = hop_seq_full(slot);
            f_inst(sample_start:sample_end) = f_IF_Hz + hop_freqs_Hz(freq_idx);
            a_inst(sample_start:sample_end) = hop_ampl(freq_idx);
        end

        phase = phi0 + 2*pi*cumsum([0, f_inst(1:end-1)]) / fs;
        Interf_sign = a_inst .* exp(1j * phase);

        jam_info.params.description       = 'frequency-hopping tone jammer';
        jam_info.params.num_hop_freqs     = numel(hop_freqs_Hz);
        jam_info.params.hop_freqs_Hz      = hop_freqs_Hz;
        jam_info.params.hop_freqs_with_IF_Hz = hop_freqs_Hz + f_IF_Hz;
        jam_info.params.hop_ampl_raw      = hop_ampl_raw;
        jam_info.params.hop_ampl_norm     = hop_ampl;
        jam_info.params.dwell_time_s      = dwell_s;
        jam_info.params.dwell_samples     = dwell_samples;
        jam_info.params.hop_sequence      = hop_seq;
        jam_info.params.initial_phase_rad = phi0;
        jam_info.params.f_IF_Hz           = f_IF_Hz;

    case 5 % single-tone FM
        cwi_freq_raw = jam_param{1};
        cwi_ampl_raw = jam_param{2};
        beta_jam     = jam_param{3};
        cwi_ampl = cwi_ampl_raw ./ cwi_ampl_raw(1);
        cwi_freq = cwi_freq_raw;

        tax1 = (0 : TotalSamples-1) / fs;
        Interf_sign = zeros(1, TotalSamples);

        for i = 1:length(cwi_ampl)
            Interf_sign = Interf_sign + cwi_ampl(i) .* ...
                exp(1j * (2*pi*cwi_freq(i)*tax1 + ...
                beta_jam(i) * sin(2*pi*cwi_freq(i)*tax1)));
        end

        jam_info.params.description       = 'single-tone FM continuous wave interference';
        jam_info.params.num_tones         = length(cwi_freq);
        jam_info.params.cwi_freq_Hz       = cwi_freq;
        jam_info.params.cwi_ampl_raw      = cwi_ampl_raw;
        jam_info.params.cwi_ampl_norm     = cwi_ampl;
        jam_info.params.beta_jam          = beta_jam;

    case 12 % multi-tone FM jammer
        cwi_freq_raw = jam_param{1};
        cwi_ampl_raw = jam_param{2};
        beta_jam     = jam_param{3};

        cwi_ampl = cwi_ampl_raw ./ cwi_ampl_raw(1);
        cwi_freq = cwi_freq_raw;

        tax1 = (0 : TotalSamples-1) / fs;
        Interf_sign = zeros(1, TotalSamples);

        for i = 1:length(cwi_ampl)
            Interf_sign = Interf_sign + cwi_ampl(i) .* ...
                exp(1j * (2*pi*cwi_freq(i)*tax1 + ...
                beta_jam(i) * sin(2*pi*cwi_freq(i)*tax1)));
        end

        jam_info.params.description       = 'multi-tone FM continuous wave interference';
        jam_info.params.num_tones         = length(cwi_freq);
        jam_info.params.cwi_freq_Hz       = cwi_freq;
        jam_info.params.cwi_ampl_raw      = cwi_ampl_raw;
        jam_info.params.cwi_ampl_norm     = cwi_ampl;
        jam_info.params.beta_jam          = beta_jam;

    case 6 % dual chirp signal
        cwi_ampl      = 1;
    
        % dual chirp函数内部已经生成up-chirp和down-chirp；
        % 所以这里强制取标量，避免jam_param里是向量时报维度错误。
        SweepRange_Hz = jam_param{1}(1);
        SweepPeriod_s = jam_param{2}(1);
        phi0          = jam_param{4}(1);
        f_IF_Hz       = jam_param{5}(1);
    
        Time_window_s = TotalSamples / fs;
    
        dualchirp_wave = Fct_generate_dualchirp_jammer( ...
            fs, SweepRange_Hz, SweepPeriod_s, Time_window_s, phi0, f_IF_Hz);
    
        Interf_sign = cwi_ampl * dualchirp_wave(1:TotalSamples);

        jam_info.params.description       = 'dual chirp jammer';
        jam_info.params.cwi_ampl          = cwi_ampl;
        jam_info.params.SweepRange_Hz     = SweepRange_Hz;
        jam_info.params.SweepPeriod_s     = SweepPeriod_s;
        jam_info.params.phi0_rad          = phi0;
        jam_info.params.f_IF_Hz           = f_IF_Hz;
        jam_info.params.Time_window_s     = Time_window_s;
        jam_info.params.chirp_slope_Hz_s  = SweepRange_Hz / SweepPeriod_s;
        jam_info.params.raw_SweepRange_Hz = jam_param{1};
        jam_info.params.raw_SweepPeriod_s = jam_param{2};
        jam_info.params.raw_phi0_rad      = jam_param{4};
        jam_info.params.raw_f_IF_Hz       = jam_param{5};

        if numel(jam_param) >= 3
            jam_info.params.jam_param_3 = jam_param{3};
        end

    case 7 % generic multi-chirp
        SweepRange_Hz = jam_param{1};
        SweepPeriod_s = jam_param{2};
        upchirp_true  = jam_param{3};
        phi0          = jam_param{4};
        f_IF_Hz       = jam_param{5};

        cwi_ampl_raw  = jam_param{6};
        cwi_ampl      = cwi_ampl_raw ./ cwi_ampl_raw(1);

        Time_window_s = TotalSamples / fs;
        Interf_sign   = zeros(1, TotalSamples);

        for i = 1:length(cwi_ampl)
            chirp_wave = Fct_generatechirp_jammer( ...
                fs, SweepRange_Hz(i), SweepPeriod_s(i), ...
                upchirp_true(i), Time_window_s, phi0(i), f_IF_Hz(i));

            Interf_sign = Interf_sign + cwi_ampl(i) .* chirp_wave(1:TotalSamples);
        end

        jam_info.params.description       = 'generic multi-chirp jammer';
        jam_info.params.num_chirps        = length(cwi_ampl);
        jam_info.params.SweepRange_Hz     = SweepRange_Hz;
        jam_info.params.SweepPeriod_s     = SweepPeriod_s;
        jam_info.params.upchirp_true      = upchirp_true;
        jam_info.params.phi0_rad          = phi0;
        jam_info.params.f_IF_Hz           = f_IF_Hz;
        jam_info.params.cwi_ampl_raw      = cwi_ampl_raw;
        jam_info.params.cwi_ampl_norm     = cwi_ampl;
        jam_info.params.Time_window_s     = Time_window_s;
        jam_info.params.chirp_slope_Hz_s  = SweepRange_Hz ./ SweepPeriod_s;

    case 8 % Borio-like chirp jammer
        cwi_ampl      = 1;
        SweepRange_Hz = jam_param{1};
        SweepPeriod_s = jam_param{2};
        upchirp_true  = jam_param{3};
        phi0          = jam_param{4};
        f_IF_Hz       = jam_param{5};
        Time_window_s = TotalSamples / fs;

        chirp_wave = Fct_generatechirp_jammer( ...
            fs, SweepRange_Hz, SweepPeriod_s, upchirp_true, ...
            Time_window_s, phi0, f_IF_Hz);

        Interf_sign = cwi_ampl * chirp_wave(1:TotalSamples);

        jam_info.params.description       = 'Borio-like chirp jammer';
        jam_info.params.cwi_ampl          = cwi_ampl;
        jam_info.params.SweepRange_Hz     = SweepRange_Hz;
        jam_info.params.SweepPeriod_s     = SweepPeriod_s;
        jam_info.params.upchirp_true      = upchirp_true;
        jam_info.params.phi0_rad          = phi0;
        jam_info.params.f_IF_Hz           = f_IF_Hz;
        jam_info.params.Time_window_s     = Time_window_s;
        jam_info.params.chirp_slope_Hz_s  = SweepRange_Hz / SweepPeriod_s;

    case 9 % DME jammer
        alfa = jam_param{1};
        dt   = jam_param{2};

        tax1 = (0 : TotalSamples-1) / fs;

        Interf_sign = exp(-alfa * 0.5 * (tax1 - dt*0.5).^2) + ...
                      exp(-alfa * 0.5 * (tax1 - 3*dt*0.5).^2);

        Interf_sign = Interf_sign / mean(abs(Interf_sign).^2);

        jam_info.params.description       = 'DME pulse-pair jammer';
        jam_info.params.alfa              = alfa;
        jam_info.params.dt_s              = dt;
        jam_info.params.pulse_1_center_s  = dt * 0.5;
        jam_info.params.pulse_2_center_s  = 3 * dt * 0.5;

    case 10 % narrowband jammer
        BW_NB_Hz = jam_param{1};

        Interf_sign = Fct_generate_NB_jammer(fs, TotalSamples, BW_NB_Hz);

        jam_info.params.description       = 'narrowband noise jammer';
        jam_info.params.BW_NB_Hz          = BW_NB_Hz;

    case 13 % pulse-train jammer
        pulse_width_s = jam_param{1};
        pulse_pattern = jam_param{2};
        f_IF_Hz       = jam_param{7};
        effective_bw_Hz = jam_param{8};

        tax1 = (0 : TotalSamples-1) / fs;
        if strcmp(pulse_pattern, 'periodic')
            pri_s = jam_param{3};
            start_delay_s = jam_param{4};
            pulse_centers_s = start_delay_s:pri_s:tax1(end);
        else
            requested_num_pulses = jam_param{5};
            min_separation_s = max(8 * pulse_width_s, 8e-6);
            pulse_centers_s = randomPulseCentersLocal(tax1(end), requested_num_pulses, min_separation_s);
            jam_param{5} = numel(pulse_centers_s);
        end
        jam_param{6} = pulse_centers_s;
        jam_info.raw_jam_param = jam_param;

        pulse_env = gaussianPulseEnvelopeLocal(tax1, pulse_centers_s, pulse_width_s);
        Interf_sign = pulse_env .* exp(1j * 2*pi*f_IF_Hz*tax1);
        Interf_sign = Interf_sign ./ sqrt(mean(abs(Interf_sign).^2) + eps);

        jam_info.params.description       = 'pulse-train jammer';
        jam_info.params.pulse_width_s     = pulse_width_s;
        jam_info.params.pulse_pattern     = pulse_pattern;
        jam_info.params.pulse_centers_s   = pulse_centers_s;
        jam_info.params.num_pulses        = numel(pulse_centers_s);
        jam_info.params.f_IF_Hz           = f_IF_Hz;
        jam_info.params.effective_bw_Hz   = effective_bw_Hz;
        if strcmp(pulse_pattern, 'periodic')
            jam_info.params.pri_s         = jam_param{3};
            jam_info.params.start_delay_s = jam_param{4};
        else
            jam_info.params.requested_num_pulses = jam_param{5};
        end

    case 14 % triangular chirp jammer
        sweep_bw_Hz = jam_param{1};
        sweep_period_s = jam_param{2};
        f_IF_Hz = jam_param{3};
        initial_phase_rad = jam_param{4};

        tax1 = (0 : TotalSamples-1) / fs;
        Interf_sign = triangularChirpWaveformLocal( ...
            tax1, sweep_bw_Hz, sweep_period_s, f_IF_Hz, initial_phase_rad);
        Interf_sign = Interf_sign ./ sqrt(mean(abs(Interf_sign).^2) + eps);

        jam_info.params.description       = 'triangular chirp jammer';
        jam_info.params.SweepRange_Hz     = sweep_bw_Hz;
        jam_info.params.SweepPeriod_s     = sweep_period_s;
        jam_info.params.f_IF_Hz           = f_IF_Hz;
        jam_info.params.phi0_rad          = initial_phase_rad;
        jam_info.params.chirp_slope_Hz_s  = sweep_bw_Hz / (sweep_period_s / 2);

    case 15 % pulsed chirp jammer
        sweep_bw_Hz = jam_param{1};
        pulse_width_s = jam_param{2};
        pri_s = jam_param{3};
        upchirp_true = jam_param{4};
        f_IF_Hz = jam_param{5};
        start_delay_s = jam_param{6};

        tax1 = (0 : TotalSamples-1) / fs;
        pulse_centers_s = start_delay_s:pri_s:tax1(end);
        Interf_sign = pulsedChirpWaveformLocal( ...
            tax1, pulse_centers_s, pulse_width_s, sweep_bw_Hz, upchirp_true, f_IF_Hz);
        Interf_sign = Interf_sign ./ sqrt(mean(abs(Interf_sign).^2) + eps);

        jam_info.params.description       = 'pulsed chirp jammer';
        jam_info.params.SweepRange_Hz     = sweep_bw_Hz;
        jam_info.params.pulse_width_s     = pulse_width_s;
        jam_info.params.pri_s             = pri_s;
        jam_info.params.upchirp_true      = upchirp_true;
        jam_info.params.f_IF_Hz           = f_IF_Hz;
        jam_info.params.start_delay_s     = start_delay_s;
        jam_info.params.pulse_centers_s   = pulse_centers_s;
        jam_info.params.num_pulses        = numel(pulse_centers_s);
        jam_info.params.chirp_slope_Hz_s  = sweep_bw_Hz / pulse_width_s;

    otherwise
        error('Unsupported jam_type = %d', jam_type);
end

%% ===== Save signal statistics before channel =====
% jam_info.signal_stats_before_channel = struct();
% jam_info.signal_stats_before_channel.power_mean = mean(abs(Interf_sign).^2);
% jam_info.signal_stats_before_channel.amp_mean   = mean(abs(Interf_sign));
% jam_info.signal_stats_before_channel.amp_max    = max(abs(Interf_sign));

%% ===== Add channel and apply JSR =====
if jam_type == 1
    Interf_sign_withch = Interf_sign;

    % jam_info.signal_stats_after_channel_before_JSR = struct();
    % jam_info.signal_stats_after_channel_before_JSR.power_mean = 0;
    % jam_info.signal_stats_after_channel_before_JSR.amp_mean   = 0;
    % jam_info.signal_stats_after_channel_before_JSR.amp_max    = 0;
    % 
    % jam_info.signal_stats_after_channel_after_JSR = struct();
    % jam_info.signal_stats_after_channel_after_JSR.power_mean = 0;
    % jam_info.signal_stats_after_channel_after_JSR.amp_mean   = 0;
    % jam_info.signal_stats_after_channel_after_JSR.amp_max    = 0;

else
    Interf_sign_withch_noJSR = Fct_add_ch_to_inputsig( ...
        Interf_sign, ...
        alpha_chG2A, ...
        delG2A, ...
        ParamChannel.Max_Doppler_G2A(gnssband), ...
        ParamSim.Nc);

    % jam_info.signal_stats_after_channel_before_JSR = struct();
    % jam_info.signal_stats_after_channel_before_JSR.power_mean = mean(abs(Interf_sign_withch_noJSR).^2);
    % jam_info.signal_stats_after_channel_before_JSR.amp_mean   = mean(abs(Interf_sign_withch_noJSR));
    % jam_info.signal_stats_after_channel_before_JSR.amp_max    = max(abs(Interf_sign_withch_noJSR));

    jam_ampl = jam_info.jam_ampl_after_JSR;
    Interf_sign_withch = jam_ampl * Interf_sign_withch_noJSR;

    % jam_info.signal_stats_after_channel_after_JSR = struct();
    % jam_info.signal_stats_after_channel_after_JSR.power_mean = mean(abs(Interf_sign_withch).^2);
    % jam_info.signal_stats_after_channel_after_JSR.amp_mean   = mean(abs(Interf_sign_withch));
    % jam_info.signal_stats_after_channel_after_JSR.amp_max    = max(abs(Interf_sign_withch));
end

end


function centers_s = randomPulseCentersLocal(duration_s, requested_count, min_separation_s)
max_count = max(1, floor(duration_s / min_separation_s));
count = min(requested_count, max_count);
centers_s = [];
attempts = 0;
max_attempts = 300;

while numel(centers_s) < count && attempts < max_attempts
    candidate = rand(1,1) * duration_s;
    if isempty(centers_s) || all(abs(candidate - centers_s) >= min_separation_s)
        centers_s(end+1) = candidate; %#ok<AGROW>
    end
    attempts = attempts + 1;
end

if numel(centers_s) < count
    centers_s = linspace(0.1 * duration_s, 0.9 * duration_s, count);
    centers_s = centers_s + (rand(size(centers_s)) - 0.5) * ...
        min(0.2 * min_separation_s, 0.05 * duration_s);
    centers_s = max(0, min(duration_s, centers_s));
end

centers_s = sort(centers_s);
end


function env = gaussianPulseEnvelopeLocal(t, pulse_centers_s, pulse_width_s)
sigma = pulse_width_s / 2.355;
env = zeros(size(t));
for ii = 1:numel(pulse_centers_s)
    env = env + exp(-0.5 * ((t - pulse_centers_s(ii)) / sigma).^2);
end
end


function y = triangularChirpWaveformLocal(t, sweep_bw_Hz, sweep_period_s, f_IF_Hz, initial_phase_rad)
u = mod(t, sweep_period_s) / sweep_period_s;
tri = 1 - 4 * abs(u - 0.5);
f_inst = f_IF_Hz + (sweep_bw_Hz / 2) * tri;
dt = [0, diff(t)];
phase = initial_phase_rad + 2*pi*cumsum(f_inst .* dt);
y = exp(1j * phase);
end


function y = pulsedChirpWaveformLocal(t, pulse_centers_s, pulse_width_s, sweep_bw_Hz, upchirp_true, f_IF_Hz)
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


function name = getJammerTypeName(jam_type)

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
