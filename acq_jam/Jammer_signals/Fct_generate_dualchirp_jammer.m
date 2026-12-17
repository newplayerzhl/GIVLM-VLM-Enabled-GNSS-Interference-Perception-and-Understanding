function [chirp_wave] = Fct_generate_dualchirp_jammer( ...
    fs, SweepRange_Hz, SweepPeriod_s, Time_window_s, phi0, f_IF_Hz)

% Generate dual chirp jammer in complex baseband.
%
% fs              : sampling frequency
% SweepRange_Hz   : sweep range, scalar
% SweepPeriod_s   : sweep period, scalar
% Time_window_s   : generated signal time length
% phi0            : initial phase, scalar
% f_IF_Hz         : IF / center frequency, scalar

%% ===== Force scalar parameters for dual-chirp mode =====
% 你的报错大概率就是这里某些参数是向量。
% dual chirp这个函数内部本身已经生成up/down两条chirp，
% 因此这里建议只取第一个参数。
SweepRange_Hz = SweepRange_Hz(1);
SweepPeriod_s = SweepPeriod_s(1);
phi0          = phi0(1);
f_IF_Hz       = f_IF_Hz(1);

if SweepPeriod_s <= 0
    error('SweepPeriod_s must be positive.');
end

if SweepRange_Hz <= 0
    error('SweepRange_Hz must be positive.');
end

%% ===== Generate exact number of samples =====
TotalSamples = round(Time_window_s * fs);
time_ax = (0 : TotalSamples-1) / fs;

%% ===== Frequency range check =====
fmin = f_IF_Hz - SweepRange_Hz/2;
fmax = f_IF_Hz + SweepRange_Hz/2;

if max(abs([fmin, fmax])) > fs/2
    error(['fmin/fmax/fs are not well chosen. ', ...
           'Need fs > ', num2str(2*max(abs([fmin, fmax]))/1e6), ' MHz']);
end

%% ===== Periodic relative time axis =====
% 范围大约是 [-SweepPeriod_s/2, SweepPeriod_s/2)
time_rel = rem(time_ax, SweepPeriod_s) - SweepPeriod_s/2;

%% ===== Chirp slope =====
mu_chirp = SweepRange_Hz / SweepPeriod_s;

%% ===== Correct linear chirp phase model =====
% 上扫频: f(t) = f_IF_Hz + mu_chirp * time_rel
% 相位: phi(t) = 2*pi*(f_IF_Hz*time_rel + 0.5*mu_chirp*time_rel.^2) + phi0
phase_up = 2*pi*(f_IF_Hz*time_rel + 0.5*mu_chirp*time_rel.^2) + phi0;

% 下扫频: f(t) = f_IF_Hz - mu_chirp * time_rel
phase_down = 2*pi*(f_IF_Hz*time_rel - 0.5*mu_chirp*time_rel.^2) + phi0;

%% ===== Dual chirp waveform =====
chirp_wave = 4*exp(1j*phase_up) - 2*exp(1j*phase_down);

end